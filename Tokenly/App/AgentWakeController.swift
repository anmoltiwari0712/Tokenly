import AppKit
import Darwin
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation
import UserNotifications

@MainActor
@Observable
final class AgentWakeController {
    var mode: AgentWakeMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "agentWakeMode")
            if mode == .off { manualUntil = nil }
            Task { await refreshState() }
        }
    }

    var acPowerOnly: Bool {
        didSet {
            UserDefaults.standard.set(acPowerOnly, forKey: "agentWakeACOnly")
            Task { await refreshState() }
        }
    }

    var minimumBatteryPercent: Int {
        didSet {
            UserDefaults.standard.set(minimumBatteryPercent, forKey: "agentWakeMinBattery")
            Task { await refreshState() }
        }
    }

    var notifyOnRunComplete: Bool {
        didSet {
            UserDefaults.standard.set(notifyOnRunComplete, forKey: "agentWakeNotifyComplete")
        }
    }

    private(set) var manualUntil: Date?
    private(set) var activeProcesses: Set<ProviderID> = []
    private(set) var listeningPorts: [ListeningPortEntry] = []
    private(set) var recentActivityAt: Date?
    private(set) var powerStatus: AgentPowerStatus = .desktopAC
    private(set) var evaluation = WakeEvaluation(
        shouldHoldAssertion: false,
        reason: "Keep-Awake is off",
        remainingManualSeconds: nil
    )
    private(set) var isAssertionHeld = false

    @ObservationIgnored private var assertionID: IOPMAssertionID = 0
    @ObservationIgnored private var watcherTask: Task<Void, Never>?
    @ObservationIgnored private var idleGraceSeconds: TimeInterval = 180
    @ObservationIgnored private var previousActiveAgents: Set<ProviderID> = []

    init() {
        let savedMode = UserDefaults.standard.string(forKey: "agentWakeMode").flatMap(AgentWakeMode.init(rawValue:)) ?? .off
        self.mode = savedMode
        self.acPowerOnly = UserDefaults.standard.bool(forKey: "agentWakeACOnly")
        let storedBattery = UserDefaults.standard.object(forKey: "agentWakeMinBattery") as? Int
        self.minimumBatteryPercent = storedBattery ?? 20
        self.notifyOnRunComplete = UserDefaults.standard.object(forKey: "agentWakeNotifyComplete") as? Bool ?? true
    }

    deinit {
        watcherTask?.cancel()
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
        }
    }

    func startMonitoring() {
        guard watcherTask == nil else { return }
        watcherTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                await self.refreshState()
                do {
                    try await Task.sleep(for: .seconds(10))
                } catch {
                    return
                }
            }
        }
    }

    func enableManual(durationMinutes: Int?) {
        manualUntil = durationMinutes.map { Date.now.addingTimeInterval(TimeInterval($0 * 60)) }
        mode = .timed
    }

    func enableSmartAuto() {
        manualUntil = nil
        mode = .smartAuto
    }

    func turnOff() {
        manualUntil = nil
        mode = .off
    }

    func recordTranscriptActivity(for providers: Set<ProviderID>, at date: Date = .now) {
        guard !providers.isEmpty else { return }
        recentActivityAt = max(recentActivityAt ?? .distantPast, date)
        if mode == .smartAuto {
            Task { await refreshState() }
        }
    }

    func releaseAssertion() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isAssertionHeld = false
    }

    func refreshState() async {
        let now = Date.now
        let (detectedProcesses, power, ports) = await Task.detached(priority: .utility) {
            (Self.detectRunningAgents(), Self.readPowerStatus(), Self.detectListeningPorts())
        }.value

        let previouslyRunning = previousActiveAgents
        previousActiveAgents = detectedProcesses
        if !detectedProcesses.isEmpty {
            recentActivityAt = now
        } else if notifyOnRunComplete && !previouslyRunning.isEmpty && mode == .smartAuto {
            let names = previouslyRunning.map(\.quotaName).sorted().joined(separator: ", ")
            await sendRunFinishedNotification(providersLabel: names)
        }

        if activeProcesses != detectedProcesses {
            activeProcesses = detectedProcesses
        }
        if listeningPorts != ports {
            listeningPorts = ports
        }
        powerStatus = power

        let decision = AgentWakePolicy.evaluate(
            mode: mode,
            manualUntil: manualUntil,
            now: now,
            activeAgents: detectedProcesses,
            lastAgentActivityAt: recentActivityAt,
            idleGraceSeconds: idleGraceSeconds,
            acPowerOnly: acPowerOnly,
            minimumBatteryPercent: minimumBatteryPercent,
            power: power
        )

        if mode == .timed, let manualUntil, now >= manualUntil {
            self.manualUntil = nil
            self.mode = .off
        }

        evaluation = decision
        applyAssertion(shouldHold: decision.shouldHoldAssertion)
    }

    private func applyAssertion(shouldHold: Bool) {
        if shouldHold && assertionID == 0 {
            var createdID: IOPMAssertionID = 0
            let reason = "Tokenly Keep-Awake Mode protecting active AI coding agents" as CFString
            let status = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &createdID
            )
            if status == kIOReturnSuccess {
                assertionID = createdID
                isAssertionHeld = true
            } else {
                isAssertionHeld = false
            }
        } else if !shouldHold && assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isAssertionHeld = false
        }
    }

    private nonisolated static func isNotificationAuthorized() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
    }

    private func sendRunFinishedNotification(providersLabel: String) async {
        guard await Self.isNotificationAuthorized() else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(providersLabel) agent run completed"
        content.body = "Keep-Awake will release automatically after the idle cooldown."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "tokenly-run-\(UUID().uuidString)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private nonisolated static func detectRunningAgents() -> Set<ProviderID> {
        let initialCount = proc_listallpids(nil, 0)
        guard initialCount > 0 else { return [] }
        let capacity = Int(initialCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bufferSize = Int32(MemoryLayout<pid_t>.size * pids.count)
        let bytesReturned = proc_listallpids(&pids, bufferSize)
        guard bytesReturned > 0 else { return [] }
        let actualCount = min(Int(bytesReturned) / MemoryLayout<pid_t>.size, pids.count)

        let selfPID = getpid()
        var found: Set<ProviderID> = []
        var nameBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        for index in 0..<actualCount {
            let pid = pids[index]
            guard pid > 0, pid != selfPID else { continue }
            var bsdInfo = proc_bsdinfo()
            let infoSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, infoSize) == infoSize,
               bsdInfo.pbi_ppid == UInt32(bitPattern: selfPID) {
                continue
            }
            let pathLen = proc_pidpath(pid, &nameBuffer, UInt32(nameBuffer.count))
            let rawName: String
            if pathLen > 0 {
                let path = String(cString: nameBuffer)
                rawName = URL(fileURLWithPath: path).lastPathComponent.lowercased()
            } else {
                var shortBuffer = [CChar](repeating: 0, count: 64)
                let shortLen = proc_name(pid, &shortBuffer, UInt32(shortBuffer.count))
                guard shortLen > 0 else { continue }
                rawName = String(cString: shortBuffer).lowercased()
            }

            switch rawName {
            case "codex":
                found.insert(.codex)
            case "claude":
                found.insert(.claudeCode)
            case "agy":
                found.insert(.antigravity)
            case "gemini":
                found.insert(.geminiCLI)
            default:
                break
            }
        }
        return found
    }

    func openPort(_ entry: ListeningPortEntry) {
        guard let url = entry.localhostURL else { return }
        NSWorkspace.shared.open(url)
    }

    func stopPort(_ entry: ListeningPortEntry) {
        guard entry.pid > 1 else { return }
        var bsdInfo = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(entry.pid, PROC_PIDTBSDINFO, 0, &bsdInfo, size) == size,
              bsdInfo.pbi_uid == getuid() else {
            return
        }
        kill(entry.pid, SIGTERM)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            await self?.refreshState()
        }
    }

    private nonisolated static func detectListeningPorts() -> [ListeningPortEntry] {
        guard let output = runLsof(arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"]) else {
            return []
        }
        let initial = DevPortParser.parseLsof(output)
        guard !initial.isEmpty else { return [] }

        let pidList = Array(Set(initial.map(\.pid))).sorted().map(String.init).joined(separator: ",")
        let cwds: [Int32: String]
        if !pidList.isEmpty, let cwdOut = runLsof(arguments: ["-a", "-d", "cwd", "-Fn", "-p", pidList]) {
            cwds = DevPortParser.parseCwdOutput(cwdOut)
        } else {
            cwds = [:]
        }
        return DevPortParser.parseLsof(output, cwdsByPID: cwds)
    }

    private nonisolated static func runLsof(arguments: [String]) -> String? {
        let executable = URL(fileURLWithPath: "/usr/sbin/lsof")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 || !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private nonisolated static func readPowerStatus() -> AgentPowerStatus {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return .desktopAC
        }

        var hasBattery = false
        var isOnAC = true
        var batteryPct: Int?

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let transport = desc[kIOPSTypeKey] as? String, transport == kIOPSInternalBatteryType {
                hasBattery = true
                if let state = desc[kIOPSPowerSourceStateKey] as? String {
                    isOnAC = (state == kIOPSACPowerValue)
                }
                if let cur = desc[kIOPSCurrentCapacityKey] as? Int,
                   let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
                    batteryPct = min(100, Swift.max(0, (cur * 100) / max))
                }
            }
        }

        return AgentPowerStatus(hasBattery: hasBattery, isOnACPower: isOnAC, batteryPercent: batteryPct)
    }
}
