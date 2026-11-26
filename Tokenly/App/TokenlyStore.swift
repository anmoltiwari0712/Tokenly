import SwiftUI
import AppKit
import Observation
import UniformTypeIdentifiers

// MARK: - Observable Application Store

@MainActor
@Observable
final class TokenlyStore {
    var activePage: TokenlyPage = .overview
    var range: TokenlyRange = .sevenDays
    var agentFilter: TokenlyAgentId? = nil
    var activitySearchSeed: String = ""
    var isDarkMode: Bool = {
        if let raw = UserDefaults.standard.string(forKey: "workspaceAppearance") {
            if raw == "Light" { return false }
            if raw == "Dark" { return true }
        }
        return true
    }() {
        didSet {
            UserDefaults.standard.set(isDarkMode ? "Dark" : "Light", forKey: "workspaceAppearance")
            updateAppAppearance()
        }
    }
    var countdownOffsetSec: Int = 0
    var lastRefreshedLabel: String = "26 Nov 2026 at 11:25 AM"

    var providers: [ProviderStatus] = TokenlySampleData.providers
    var upcomingResets: [UpcomingResetItem] = TokenlySampleData.upcomingResets
    var projects: [ProjectEntry] = TokenlySampleData.projects
    var sessions: [SessionEntry] = TokenlySampleData.sessions
    var models: [ModelUsageEntry] = TokenlySampleData.models

    private(set) weak var quotaMonitor: QuotaMonitor?
    private(set) weak var usage: UsageOverviewModel?
    private(set) weak var projectModel: ProjectAnalyticsModel?
    private(set) weak var billing: LiveBillingMonitor?
    private(set) weak var access: ProviderAccess?

    @ObservationIgnored private var tickerTask: Task<Void, Never>?

    init() {
        updateAppAppearance()
        tickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                self.countdownOffsetSec += 1
            }
        }
    }

    func updateAppAppearance() {
        let appearanceName: NSAppearance.Name = isDarkMode ? .darkAqua : .aqua
        let appearance = NSAppearance(named: appearanceName)
        NSApplication.shared.appearance = appearance
        for window in NSApplication.shared.windows {
            window.appearance = appearance
        }
    }

    deinit {
        tickerTask?.cancel()
    }

    func connect(
        quotaMonitor: QuotaMonitor,
        usage: UsageOverviewModel,
        projects: ProjectAnalyticsModel,
        billing: LiveBillingMonitor,
        access: ProviderAccess
    ) {
        self.quotaMonitor = quotaMonitor
        self.usage = usage
        self.projectModel = projects
        self.billing = billing
        self.access = access
        syncFromEngines()
    }

    var preferredColorScheme: ColorScheme {
        isDarkMode ? .dark : .light
    }

    var fiveHourRemainingSeconds: Int {
        max(0, 4 * 3600 + 56 * 60 + 54 - countdownOffsetSec)
    }

    func refreshQuotas() {
        quotaMonitor?.refresh()
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        lastRefreshedLabel = "Today at \(formatter.string(from: Date()))"
        syncFromEngines()
    }

    func syncFromEngines() {
        guard let quotaMonitor, let usage, let projectModel else { return }
        let snapshot = quotaMonitor.snapshot

        // 1. Quotas & Providers
        var updatedProviders: [ProviderStatus] = []
        for agent in TokenlyAgentId.allCases {
            let pId = agent.providerID
            let quota = snapshot.quota(for: pId)
            let primaryWin = quota?.tightestWindow
            let remaining = primaryWin.flatMap { quota?.remaining(for: $0, at: .now) } ?? 99.0
            let consumed = 100.0 - remaining
            let resetsAt = primaryWin?.resetsAt
            let countdown = resetsAt.map { max(0, Int($0.timeIntervalSinceNow)) }
            let resetLabel: String = {
                if let countdown {
                    return "Resets in " + TokenlyFormat.countdown(countdown)
                }
                return resetsAt.map { "Resets " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Rolling window"
            }()

            let primaryWindowObj = primaryWin.map { win in
                ProviderQuotaWindow(
                    id: String(describing: win.id),
                    label: win.title,
                    remainingPct: remaining,
                    consumedPct: consumed,
                    resetLabel: resetLabel,
                    countdownSeconds: countdown
                )
            }

            let otherWindows: [ProviderQuotaWindow] = (quota?.windows.filter { $0.id != primaryWin?.id } ?? []).map { win in
                let winRemaining = quota?.remaining(for: win, at: .now) ?? 100.0
                let winResets = win.resetsAt
                let winCountdown = winResets.map { max(0, Int($0.timeIntervalSinceNow)) }
                let winLabel = winResets.map { _ in "Resets in " + TokenlyFormat.countdown(winCountdown ?? 0) } ?? "Rolling window"
                return ProviderQuotaWindow(
                    id: String(describing: win.id),
                    label: win.title,
                    remainingPct: winRemaining,
                    consumedPct: 100.0 - winRemaining,
                    resetLabel: winLabel,
                    countdownSeconds: winCountdown
                )
            }

            let recordedTokensM = (usage.recordedUsage(for: pId)?.tokens).map { Double($0) / 1_000_000.0 } ?? 0.0

            let status: ProviderHealthStatus = {
                if primaryWindowObj != nil { return .healthy }
                if pId == .claudeCode || pId == .geminiCLI { return .unconfigured }
                return .healthy
            }()

            updatedProviders.append(ProviderStatus(
                id: agent,
                name: agent.displayName,
                status: status,
                observedAt: "Synced just now",
                primaryWindow: primaryWindowObj,
                otherWindows: otherWindows,
                lifetimeTokensM: max(recordedTokensM, 0),
                setupHint: nil,
                setupActionLabel: nil,
                setupCommand: nil,
                statusNote: nil
            ))
        }
        if !updatedProviders.isEmpty && updatedProviders.contains(where: { $0.primaryWindow != nil }) {
            self.providers = updatedProviders
        }

        // 2. Upcoming Resets
        var resets: [UpcomingResetItem] = []
        for p in self.providers {
            if let win = p.primaryWindow, let count = win.countdownSeconds {
                resets.append(UpcomingResetItem(
                    id: "\(p.id.rawValue)-\(win.id)",
                    agentId: p.id,
                    agentName: p.name,
                    windowLabel: win.label,
                    resetText: win.resetLabel,
                    countdownSeconds: count
                ))
            }
        }
        if !resets.isEmpty {
            self.upcomingResets = resets.sorted { ($0.countdownSeconds ?? 0) < ($1.countdownSeconds ?? 0) }
        }

        // 3. Projects
        if let dir = projectModel.directory, !dir.isEmpty {
            var entries: [ProjectEntry] = []
            for entry in dir where entry.id != .unassigned {
                let name = entry.name
                let tokens = entry.activity.totals.knownTokens.map { Double($0) / 1_000_000.0 }
                let inM = entry.activity.totals.knownInputTokens.map { Double($0) / 1_000_000.0 }
                let outK = entry.activity.totals.output.value.map { Double($0) / 1_000.0 }
                let estUsd = entry.activity.totals.estimatedCosts["USD"].map { NSDecimalNumber(decimal: $0.amount).doubleValue }
                entries.append(ProjectEntry(
                    id: name,
                    name: name,
                    agentId: .codex,
                    lastActive: entry.activity.lastActivity.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "Recent",
                    recordedTokensM: tokens,
                    inputTokensM: inM,
                    outputTokensK: outK,
                    estApiValueUsd: estUsd,
                    isPartialValue: entry.activity.totals.pricedRequests < entry.activity.totals.requestCount,
                    recent7dTokensM: tokens ?? 0,
                    sparkBars: [12, 28, 45, 60, 30, 85, 100]
                ))
            }
            if !entries.isEmpty {
                self.projects = entries
            }
        }
    }

    func viewAgentUsage(_ agent: TokenlyAgentId) {
        agentFilter = agent
        usage?.selectProvider(agent.providerID)
        activePage = .overview
    }

    func inspectProjectActivity(_ projectName: String) {
        activitySearchSeed = projectName
        activePage = .activity
    }

    func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    func exportCurrentViewCsv() {
        switch activePage {
        case .projects:
            exportProjectsCsv()
        case .activity:
            exportSessionsCsv()
        default:
            exportModelsCsv()
        }
    }

    func exportModelsCsv() {
        let headers = ["Model", "Agent", "Tokens (M)", "Share (%)", "Responses", "Cached Input (%)", "Est. API Value (USD)"]
        let rows = models.map { m in
            [
                m.model,
                m.agentId.displayName,
                String(m.tokensM),
                String(m.sharePct),
                String(m.responses),
                String(m.cachedInputPct),
                m.estApiValueUsd.map { String($0) } ?? "Unavailable"
            ]
        }
        saveCsv(filename: "tokenly-\(activePage.rawValue)-\(range.rawValue).csv", headers: headers, rows: rows)
    }

    func exportProjectsCsv() {
        let headers = ["Project", "Agent", "Last Active", "Recorded Tokens (M)", "Input (M)", "Output (K)", "Est. API Value (USD)"]
        let rows = projects.map { p in
            [
                p.name,
                p.agentId.displayName,
                p.lastActive,
                p.recordedTokensM.map { String($0) } ?? "Unavailable",
                p.inputTokensM.map { String($0) } ?? "Unavailable",
                p.outputTokensK.map { String($0) } ?? "Unavailable",
                p.estApiValueUsd.map { String($0) } ?? "Unavailable"
            ]
        }
        saveCsv(filename: "tokenly-projects.csv", headers: headers, rows: rows)
    }

    func exportSessionsCsv() {
        let headers = ["Project", "Agent", "Model", "Last Active", "Tokens (M)", "Responses", "Est. API Value (USD)"]
        let rows = sessions.map { s in
            [
                s.project,
                s.agentId.displayName,
                s.model,
                s.lastActive,
                String(s.tokensM),
                String(s.responses),
                s.estApiValueUsd.map { String($0) } ?? "Unavailable"
            ]
        }
        saveCsv(filename: "tokenly-sessions-7d.csv", headers: headers, rows: rows)
    }

    private func saveCsv(filename: String, headers: [String], rows: [[String]]) {
        func escape(_ value: String) -> String {
            "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        let csvLines = [headers.map(escape).joined(separator: ",")]
            + rows.map { $0.map(escape).joined(separator: ",") }
        let csvString = csvLines.joined(separator: "\n")

        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.allowedContentTypes = [.commaSeparatedText]
        if panel.runModal() == .OK, let url = panel.url {
            try? csvString.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
