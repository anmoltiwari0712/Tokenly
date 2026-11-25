import Observation
import UserNotifications

@MainActor
@Observable
final class QuotaMonitor {
    private(set) var indicatorDate = Date.now
    private(set) var snapshot = QuotaSnapshot.unavailable
    private(set) var isRefreshing = false
    private(set) var refreshFailed = false
    private(set) var isRequestingNotifications = false
    private(set) var notificationsEnabled = UserDefaults.standard.bool(forKey: "quotaNotifications")

    @ObservationIgnored private var scheduledRefresh: Task<Void, Never>?

    func refresh() {
        guard !isRefreshing else { return }
        scheduledRefresh?.cancel()
        indicatorDate = .now
        isRefreshing = true
        Task {
            do {
                let latest = try await CodexQuotaClient().fetch()
                let alerts = latest.alerts(since: snapshot)
                indicatorDate = .now
                snapshot = latest
                refreshFailed = false
                await WidgetSnapshotPublisher.shared.publish(latest)
                if notificationsEnabled { await notify(alerts) }
            } catch {
                refreshFailed = true
                // Invalidate persisted data from a prior launch when the account cannot be checked.
                if snapshot.updatedAt == nil { await WidgetSnapshotPublisher.shared.publish(snapshot) }
            }
            isRefreshing = false
            scheduleRefresh()
        }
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

    private func notify(_ windows: [QuotaWindow]) async {
        for window in windows {
            let content = UNMutableNotificationContent()
            content.title = window.status == .exhausted ? "Codex allowance exhausted" : "Codex allowance running low"
            content.body = "\(window.title) · \(window.remainingPercent)% remaining"
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
}
