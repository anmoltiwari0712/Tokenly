import Foundation
import Observation

@MainActor @Observable
final class ProjectAnalyticsModel {
    var range: OverviewRange = .week {
        didSet { if range != oldValue { reports = nil; refresh() } }
    }
    var selection: ProjectSelection?
    private(set) var reports: ProjectReports?
    private(set) var issue: String?
    private(set) var isSaving = false

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var history: [ProviderID: Int]?
    @ObservationIgnored private var calendar: Calendar?
    @ObservationIgnored private var day: Date?
    @ObservationIgnored private var needsWidget = true

    func historyDidUpdate(_ counts: [ProviderID: Int]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard history != counts || self.calendar != calendar || day != today
                || (issue != nil && loadTask == nil && !isSaving) else { return }
        history = counts
        self.calendar = calendar
        day = today
        needsWidget = true
        refresh()
    }

    func refresh() {
        loadTask?.cancel()
        let range = range
        let updateWidget = needsWidget
        loadTask = Task {
            defer { if !Task.isCancelled { loadTask = nil } }
            do {
                let repository = try await SQLiteUsageRepository.open()
                let calendar = Calendar.current
                let now = Date.now
                let today = calendar.startOfDay(for: now)
                let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
                let start = range == .allTime ? nil : calendar.date(byAdding: .day, value: 1 - range.dayCount, to: today)
                let report = try await repository.projectReports(starting: start, through: now, calendar: calendar)
                try Task.checkCancellation()
                reports = report
                if case .project(let id) = selection {
                    if let target = report.catalog.redirects[id] {
                        selection = .project(target)
                    } else if !report.catalog.projects.contains(where: { $0.id == id }) {
                        selection = nil
                    }
                }
                if selection == nil {
                    let active = report.catalog.projects.filter { $0.mergedInto == nil }
                    let first = active.max {
                        let left = report.reports[.project($0.id)]?.usage.totals.knownTokens ?? 0
                        let right = report.reports[.project($1.id)]?.usage.totals.knownTokens ?? 0
                        return left < right
                    }
                    selection = first.map { .project($0.id) } ?? .unassigned
                }
                if updateWidget {
                    let weeklyReport = range == .week
                        ? report : try await repository.projectReports(starting: week, through: now, calendar: calendar)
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

    enum Change {
        case create(URL)
        case rename(UUID, String)
        case merge(UUID, UUID)
        case restore(UUID)
        case assign(ProjectSessionKey, ProjectSelection?)
    }

    func apply(_ change: Change, usage: UsageOverviewModel) async -> Bool {
        guard !isSaving else { return false }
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
