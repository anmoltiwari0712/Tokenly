import Observation
import UserNotifications

@MainActor
@Observable
final class QuotaMonitor {
    private(set) var indicatorDate = Date.now
    private(set) var snapshot = QuotaSnapshot.unavailable
    private(set) var isRefreshing = false
    private(set) var refreshIssues: [ProviderID: String] = [:]
    private(set) var isRequestingNotifications = false
    private(set) var notificationAuthorization: UNAuthorizationStatus?
    private(set) var notificationsEnabled = UserDefaults.standard.bool(forKey: "quotaNotifications")

    @ObservationIgnored private var scheduledRefresh: Task<Void, Never>?
    @ObservationIgnored private var claudeWatcher: Task<Void, Never>?

    private(set) var warningPercent = (UserDefaults.standard.object(forKey: "quotaWarningPercent") as? Int) ?? 20
    private(set) var focusConfig: BuilderFocusConfig = QuotaMonitor.loadFocusConfig()
    private(set) var activeFocusNudges: [FocusNudge] = []

    var topFocusNudge: FocusNudge? { activeFocusNudges.first }

    private var notifiedFocusNudgeIDs: [String] = UserDefaults.standard.stringArray(forKey: "notifiedFocusNudgeIDs") ?? []

    private static func loadFocusConfig() -> BuilderFocusConfig {
        guard let data = UserDefaults.standard.data(forKey: "builderFocusConfig"),
              let decoded = try? JSONDecoder().decode(BuilderFocusConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    func updateFocusConfig(_ mutate: (inout BuilderFocusConfig) -> Void) {
        var updated = focusConfig
        mutate(&updated)
        focusConfig = updated
        if let encoded = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(encoded, forKey: "builderFocusConfig")
        }
        Task { await evaluateFocusNudges(at: .now) }
    }

    func setWarningPercent(_ value: Int) {
        guard (1...99).contains(value), warningPercent != value else { return }
        warningPercent = value
        UserDefaults.standard.set(value, forKey: "quotaWarningPercent")
        snapshot = QuotaSnapshot(providers: snapshot.providers.map { quota in
            var updated = quota
            updated.warningPercent = value
            return updated
        })
        let latest = snapshot
        Task { await WidgetSnapshotPublisher.shared.publish(latest) }
    }

    func refresh() {
        guard !isRefreshing else { return }
        scheduledRefresh?.cancel()
        startClaudeWatcher()
        indicatorDate = .now
        isRefreshing = true
        Task {
            async let codex = Self.readCodex()
            async let antigravity = Self.readAntigravity()
            await apply(.codex, result: codex)
            await apply(.antigravity, result: antigravity)
            isRefreshing = false
            await WidgetSnapshotPublisher.shared.publish(snapshot)
            scheduleRefresh()
        }
    }

    private struct ReadResult: Sendable {
        let quota: ProviderQuota?
        let issue: String?
    }

    private nonisolated static func readCodex() async -> ReadResult {
        do {
            let observation = try await CodexQuotaClient().fetch()
            return ReadResult(quota: observation.quota(for: .codex), issue: nil)
        } catch {
            return ReadResult(quota: nil, issue: "Live quota refresh failed")
        }
    }

    private nonisolated static func readAntigravity() async -> ReadResult {
        do {
            return ReadResult(quota: try await AntigravityQuotaClient().fetch(), issue: nil)
        } catch AntigravityQuotaClient.Failure.executableUnavailable {
            return ReadResult(quota: nil, issue: "Antigravity CLI is required for live quota")
        } catch AntigravityQuotaClient.Failure.unsupportedVersion {
            return ReadResult(quota: nil, issue: "Update Antigravity CLI to check quota")
        } catch {
            return ReadResult(quota: nil, issue: "Couldn’t read Antigravity CLI quota")
        }
    }

    private func apply(_ provider: ProviderID, result: ReadResult) async {
        refreshIssues[provider] = result.issue
        if let quota = result.quota {
            await updateSnapshot(for: provider, observation: quota)
        }
    }

    private func updateSnapshot(for provider: ProviderID, observation: ProviderQuota?) async {
        var configured = observation
        configured?.warningPercent = warningPercent
        let latest = snapshot.replacing(provider, with: configured)
        guard latest != snapshot else { return }
        let alerts = latest.alerts(since: snapshot, for: provider)
        indicatorDate = .now
        snapshot = latest
        await WidgetSnapshotPublisher.shared.publish(latest)
        if notificationsEnabled { await notify(alerts, provider: provider) }
        await evaluateFocusNudges(at: .now)
    }

    func evaluateFocusNudges(at date: Date) async {
        let nudges = BuilderFocusEngine.evaluate(snapshot: snapshot, at: date, config: focusConfig)
        activeFocusNudges = nudges
        guard notificationsEnabled,
              focusConfig.isEnabled,
              !focusConfig.isWithinQuietHours(at: date) else { return }

        var newlyTriggered: [FocusNudge] = []
        for nudge in nudges where !notifiedFocusNudgeIDs.contains(nudge.id) {
            newlyTriggered.append(nudge)
            notifiedFocusNudgeIDs.append(nudge.id)
        }
        guard !newlyTriggered.isEmpty else { return }
        if notifiedFocusNudgeIDs.count > 64 {
            notifiedFocusNudgeIDs = Array(notifiedFocusNudgeIDs.suffix(64))
        }
        UserDefaults.standard.set(notifiedFocusNudgeIDs, forKey: "notifiedFocusNudgeIDs")
        await notifyFocus(newlyTriggered)
    }

    private func refreshClaude() async {
        let quota = await Task.detached(priority: .utility) { ClaudeQuotaCapture.read() }.value
        await updateSnapshot(for: .claudeCode, observation: quota)
    }

    private func startClaudeWatcher() {
        guard claudeWatcher == nil else { return }
        claudeWatcher = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                await self?.refreshClaude()
                do { try await Task.sleep(for: .seconds(10)) }
                catch { return }
            }
        }
    }

    func refreshNotificationAuthorization() async {
        notificationAuthorization = await Self.systemNotificationAuthorization()
    }

    private nonisolated static func systemNotificationAuthorization() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        guard !isRequestingNotifications else { return }
        isRequestingNotifications = true
        Task {
            defer { isRequestingNotifications = false }
            if enabled {
                let center = UNUserNotificationCenter.current()
                // Leave this preference off if system authorization is unavailable.
                notificationsEnabled = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
            } else {
                notificationsEnabled = false
            }
            UserDefaults.standard.set(notificationsEnabled, forKey: "quotaNotifications")
            await refreshNotificationAuthorization()
        }
    }

    private func scheduleRefresh() {
        let now = Date.now
        let nextTransition = snapshot.transitions(after: now).first
        let delay = nextTransition.map { min(300, $0.timeIntervalSince(now)) } ?? 300
        scheduledRefresh = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            self?.refresh()
        }
    }

    private func notify(_ windows: [QuotaWindow], provider: ProviderID) async {
        for window in windows {
            let content = UNMutableNotificationContent()
            content.title = window.status == .exhausted
                ? "\(provider.quotaName) allowance exhausted" : "\(provider.quotaName) allowance running low"
            content.body = "\(window.title) · \(window.percentLabel) remaining"
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    private func notifyFocus(_ nudges: [FocusNudge]) async {
        for nudge in nudges {
            let content = UNMutableNotificationContent()
            content.title = nudge.headline
            content.body = nudge.detail
            content.sound = .default
            let request = UNNotificationRequest(identifier: "focus-\(nudge.id)", content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    func sendTestNotification() {
        Task {
            let center = UNUserNotificationCenter.current()
            if await Self.systemNotificationAuthorization() == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            await refreshNotificationAuthorization()
            guard notificationAuthorization == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = "Tokenly · Builder’s Focus"
            content.body = "Test notification: Your 5-hour Codex window resets in 45m with 82% remaining."
            content.sound = .default
            let request = UNNotificationRequest(identifier: "tokenly-test-\(UUID().uuidString)", content: content, trigger: nil)
            try? await center.add(request)
        }
    }
}
