import OSLog
import WidgetKit

actor WidgetSnapshotPublisher {
    static let shared = WidgetSnapshotPublisher()

    private let logger = Logger(subsystem: "com.tokenly.app", category: "widgets")

    func publish(_ quotas: QuotaSnapshot) {
        guard let file = WidgetSnapshotStore.sharedFile() else { return }

        let snapshot = WidgetSnapshot(version: WidgetSnapshot.currentVersion, isDemo: false, quotas: quotas, usage: nil)
        guard WidgetSnapshotStore.load(from: file) != snapshot else { return }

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
