import OSLog
import WidgetKit

actor WidgetSnapshotPublisher {
    static let shared = WidgetSnapshotPublisher()

    private let logger = Logger(subsystem: "com.tokenly.app", category: "widgets")

    func publish(_ quotas: QuotaSnapshot) {
        guard let file = WidgetSnapshotStore.sharedFile(),
              WidgetSnapshotStore.load(from: file).map({ $0.updatedAt < quotas.updatedAt }) ?? true else { return }

        let demo = OverviewDemoData(referenceDate: quotas.updatedAt)
        let week = demo.summary(for: .week)
        let snapshot = WidgetSnapshot(
            version: WidgetSnapshot.currentVersion,
            updatedAt: quotas.updatedAt,
            isDemo: true,
            quotas: quotas.providers.map { quota in
                WidgetQuota(provider: quota.id, remainingPercent: quota.remainingPercent, resetsAt: quota.resetsAt)
            },
            usage: WidgetUsage(
                todayTokens: demo.summary(for: .today).tokens,
                weeklyTokens: week.tokens,
                weeklyTopProject: week.topProject,
                weeklyEstimatedValueCents: week.estimatedValueCents
            )
        )

        do {
            try WidgetSnapshotStore.write(snapshot, to: file)
            for kind in TokenlyWidgetKind.allCases {
                WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
            }
        } catch {
            logger.error("Could not write the widget snapshot: \(error.localizedDescription, privacy: .private)")
        }
    }
}
