import OSLog
import WidgetKit

actor WidgetSnapshotPublisher {
    static let shared = WidgetSnapshotPublisher()

    private let logger = Logger(subsystem: "com.tokenly.app", category: "widgets")
    private var quotas = QuotaSnapshot.unavailable
    private var projects: WidgetProjects?
    private var projectsCleared = false

    func publish(_ quotas: QuotaSnapshot) {
        self.quotas = quotas
        publishSnapshot()
    }

    func publishProjects(_ projects: WidgetProjects) {
        self.projects = projects
        projectsCleared = false
        publishSnapshot()
    }

    func clearProjects() {
        projects = nil
        projectsCleared = true
        publishSnapshot()
    }

    private func publishSnapshot() {
        guard let file = WidgetSnapshotStore.sharedFile() else { return }

        let previous = WidgetSnapshotStore.load(from: file)
        let snapshot = WidgetSnapshot(version: WidgetSnapshot.currentVersion, isDemo: false, quotas: quotas, usage: nil,
                                      projects: projectsCleared ? nil : projects ?? previous?.projects)
        guard previous != snapshot else { return }

        do {
            try WidgetSnapshotStore.write(snapshot, to: file)
            for kind in TokenlyWidgetKind.allCases {
                if kind == .project && previous?.projects == snapshot.projects { continue }
                if kind != .project && previous?.quotas == snapshot.quotas && previous?.usage == snapshot.usage { continue }
                WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
            }
        } catch {
            logger.error("Could not write the widget snapshot: \(error.localizedDescription, privacy: .private)")
        }
    }
}
