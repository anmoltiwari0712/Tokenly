import Foundation
import Observation

@MainActor @Observable
final class ProjectAnalyticsModel {
    private(set) var range: OverviewRange = .allTime
    private(set) var provider: ProviderID?
    private(set) var selection: ProjectSelection?
    private(set) var directory: [ProjectDirectoryEntry]?
    private(set) var reports: ProjectReports?
    private(set) var issue: String?
    private(set) var isSaving = false
    private(set) var financeRevision = 0

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var recordCounts: [ProviderID: Int] = [:]
    @ObservationIgnored private var calendar: Calendar?
    @ObservationIgnored private var day: Date?
    @ObservationIgnored private var needsWidget = true
    @ObservationIgnored private var suspended = false

    func historyDidUpdate(provider: ProviderID, count: Int?, attributionChanged: Bool) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let usageChanged = count.map { recordCounts.updateValue($0, forKey: provider) != $0 } ?? false
        guard attributionChanged || usageChanged || self.calendar != calendar || day != today
                || (issue != nil && loadTask == nil && !isSaving) else { return }
        self.calendar = calendar
        day = today
        needsWidget = true
        refresh()
    }

    func selectRange(_ range: OverviewRange) {
        guard range != self.range else { return }
        open(selection, range: range, provider: provider)
    }

    func open(_ selection: ProjectSelection?, range: OverviewRange = .allTime, provider: ProviderID? = nil) {
        self.provider = provider
        self.selection = selection
        reports = nil
        self.range = range
        refresh()
    }

    func refresh() {
        guard !suspended else { return }
        loadTask?.cancel()
        let range = range
        let provider = provider
        let updateWidget = needsWidget
        loadTask = Task {
            defer { if !Task.isCancelled { loadTask = nil } }
            do {
                let repository = try await SQLiteUsageRepository.open()
                let calendar = Calendar.current
                let now = Date.now
                let today = calendar.startOfDay(for: now)
                let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
                if updateWidget || directory == nil {
                    let entries = try await repository.projectDirectory(through: now)
                    try Task.checkCancellation()
                    directory = entries
                    financeRevision += 1
                }

                var report: ProjectReports?
                if selection != nil {
                    let start = range == .allTime ? nil : calendar.date(byAdding: .day, value: 1 - range.dayCount, to: today)
                    let detail = try await repository.projectReports(starting: start, through: now, calendar: calendar, provider: provider)
                    try Task.checkCancellation()
                    if case .project(let id) = selection {
                        if let target = detail.catalog.redirects[id] {
                            selection = .project(target)
                        } else if !detail.catalog.projects.contains(where: { $0.id == id }) {
                            selection = nil
                        }
                    }
                    reports = detail
                    report = detail
                }
                if updateWidget {
                    let weeklyReport: ProjectReports
                    if range == .week, provider == nil, let report {
                        weeklyReport = report
                    } else {
                        weeklyReport = try await repository.projectReports(starting: week, through: now, calendar: calendar)
                    }
                    try Task.checkCancellation()
                    if let snapshot = weeklyReport.widgetProjects(calendar: calendar) {
                        await WidgetSnapshotPublisher.shared.publishProjects(snapshot)
                    }
                    if !Task.isCancelled { needsWidget = false }
                }
                try Task.checkCancellation()
                issue = nil
            } catch {
                if !Task.isCancelled { issue = "Couldn’t load project usage." }
            }
        }
    }

    func suspend() {
        suspended = true
        loadTask?.cancel()
    }

    func reloadDirectory() async {
        guard !suspended else { return }
        needsWidget = true
        refresh()
        await loadTask?.value
    }

    func waitUntilIdle() async {
        await loadTask?.value
        while isSaving { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func historyWasCleared() {
        selection = nil
        directory = []
        reports = nil
        recordCounts.removeAll()
        financeRevision += 1
    }

    func resume() {
        suspended = false
        needsWidget = true
        refresh()
    }

    enum Change {
        case create(URL)
        case rename(UUID, String)
        case merge(UUID, UUID)
        case restore(UUID)
        case assign(ProjectSessionKey, ProjectSelection?)
    }

    func apply(_ change: Change, usage: UsageOverviewModel) async -> Bool {
        guard !isSaving, !suspended else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let repository = try await SQLiteUsageRepository.open()
            switch change {
            case .create(let url): selection = .project(try await repository.createProject(at: url))
            case .rename(let id, let name): try await repository.renameProject(id, to: name)
            case .merge(let source, let target):
                try await repository.mergeProject(source, into: target)
                selection = .project(target)
            case .restore(let id):
                try await repository.restoreProject(id)
                selection = .project(id)
            case .assign(let session, let target): try await repository.correctProject(for: session, to: target)
            }
            needsWidget = true
            refresh()
            await usage.projectCorrectionsDidChange()
            return true
        } catch {
            issue = error.localizedDescription
            return false
        }
    }
}
