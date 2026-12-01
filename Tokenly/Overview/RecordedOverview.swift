import Foundation
import Observation

struct RecordedOverview: Sendable {
    struct Period: Sendable {
        let tokens: Int64?
        let requests: Int
        let actualCosts: [String: CurrencyTotal]
        let today: Date
    }

    let periods: [OverviewRange: Period]

    static func load(from repository: SQLiteUsageRepository, provider: ProviderID,
                     now: Date = .now, calendar: Calendar = .current) async throws -> Self {
        let records = try await repository.records(matching: UsageQuery(providerID: provider))
        let today = calendar.startOfDay(for: now)
        var periods: [OverviewRange: Period] = [:]
        for range in OverviewRange.allCases {
            let start = range == .allTime ? Date.distantPast
                : calendar.date(byAdding: .day, value: 1 - range.dayCount, to: today) ?? today
            var totals = UsageTotals()
            for record in records where record.timestamp >= start && record.timestamp <= now {
                try Task.checkCancellation()
                try totals.add(record)
            }
            periods[range] = Period(tokens: totals.knownTokens, requests: totals.requestCount,
                                    actualCosts: totals.actualCosts, today: today)
        }
        return Self(periods: periods)
    }

    static func boundaries(from start: Date, to end: Date, range: OverviewRange, calendar: Calendar) -> [Date] {
        let unit: Calendar.Component = range == .today ? .hour : .day
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        let stride = range == .allTime ? max(7, (days + 31) / 32) : 1
        var dates = [start]
        var date = start
        while let next = calendar.date(byAdding: unit, value: stride, to: date), next > date && next < end {
            date = unit == .day ? calendar.startOfDay(for: next) : next
            dates.append(date)
        }
        if end > start { dates.append(end) }
        return dates
    }


}

@MainActor @Observable
final class UsageOverviewModel {
    enum Source: String, CaseIterable {
        case all = "All agents"
        case demo = "Demo"
        case codex = "Codex"
        case claudeCode = "Claude Code"
        case antigravity = "Antigravity"
        case geminiCLI = "Gemini CLI"

        var providerID: ProviderID? {
            switch self {
            case .demo, .all: nil
            case .codex: .codex
            case .claudeCode: .claudeCode
            case .antigravity: .antigravity
            case .geminiCLI: .geminiCLI
            }
        }
    }

    struct ImportStatus {
        var report: HistoricalImportReport?
        var checkedAt: Date?
        var message: String?
    }

    var source: Source = .all

    var overview: RecordedOverview? { source.providerID.flatMap { history[$0] } }

    func recordedUsage(for provider: ProviderID, range: OverviewRange = .allTime) -> RecordedOverview.Period? {
        history[provider]?.periods[range]
    }

    func importStatus(for provider: ProviderID) -> ImportStatus? {
        status[provider]
    }

    func lastImport(for provider: ProviderID) -> Date? {
        UserDefaults.standard.object(forKey: "historyImportDate." + provider.rawValue) as? Date
    }

    func selectProvider(_ provider: ProviderID) {
        if let source = Source.allCases.first(where: { $0.providerID == provider }) {
            self.source = source
        }
    }

    private var history: [ProviderID: RecordedOverview] = [:]
    private var calendars: [ProviderID: Calendar] = [:]
    private var status: [ProviderID: ImportStatus] = [:]
    @ObservationIgnored private var monitoringTask: Task<Void, Never>?
    @ObservationIgnored private var projectRevision = 0
    @ObservationIgnored private var monitorRestart: Task<Void, Never>?
    @ObservationIgnored var onActiveTranscriptActivity: ((Set<ProviderID>) -> Void)?
    private(set) var isClearingHistory = false
    private(set) var isRefreshingProjects = false
    private(set) var projectRefreshIssue: String?

    private struct Collector {
        let adapter: any HistoricalUsageAdapter
        let home: URL
    }

    func startMonitoring(projects: ProjectAnalyticsModel, access: ProviderAccess) {
        guard monitoringTask == nil else { return }
        monitoringTask = Task { [weak self] in
            let collectors: [Collector] = [
                Collector(adapter: CodexImporter(), home: CodexImporter.defaultHome()),
                Collector(adapter: ClaudeCodeImporter(), home: ClaudeCodeImporter.defaultHome()),
                Collector(adapter: AntigravityImporter(), home: AntigravityImporter.defaultHome()),
                Collector(adapter: GeminiCLIImporter(), home: GeminiCLIImporter.defaultHome())
            ]
            var repository: SQLiteUsageRepository?
            while !Task.isCancelled, self != nil {
                if repository == nil { repository = try? await SQLiteUsageRepository.open() }
                if let repository {
                    await self?.refresh(collectors, repository: repository, projects: projects, access: access)
                } else if !Task.isCancelled {
                    for collector in collectors {
                        self?.status[collector.adapter.providerID, default: ImportStatus()].message = "Could not open recorded usage."
                    }
                }
                if let self, !Task.isCancelled, self.isRefreshingProjects || self.projectRefreshIssue != nil {
                    if self.isRefreshingProjects {
                        await projects.reloadDirectory()
                        guard !Task.isCancelled else { return }
                    }
                    let failedProviders = collectors.compactMap { collector -> String? in
                        let provider = collector.adapter.providerID
                        guard !access.paused.contains(provider),
                              let status = self.status[provider],
                              status.message != nil || (status.report?.unreadableLocations ?? 0) > 0 else { return nil }
                        return provider.quotaName
                    }
                    self.projectRefreshIssue = failedProviders.isEmpty ? nil : failedProviders.formatted(.list(type: .and))
                    self.isRefreshingProjects = false
                }
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
            }
        }
    }

    func refreshMonitoring(projects: ProjectAnalyticsModel, access: ProviderAccess) {
        guard !isClearingHistory else { return }
        guard monitorRestart == nil else { return }
        let previous = monitoringTask
        previous?.cancel()
        monitorRestart = Task {
            await previous?.value
            monitoringTask = nil
            monitorRestart = nil
            if !isClearingHistory { startMonitoring(projects: projects, access: access) }
        }
    }

    func refreshProjects(projects: ProjectAnalyticsModel, access: ProviderAccess) {
        guard !isClearingHistory, !isRefreshingProjects else { return }
        isRefreshingProjects = true
        projectRefreshIssue = nil
        refreshMonitoring(projects: projects, access: access)
    }

    func clearHistory(projects: ProjectAnalyticsModel, access: ProviderAccess) async throws {
        guard !isClearingHistory else { return }
        isClearingHistory = true
        isRefreshingProjects = false
        projectRefreshIssue = nil
        projects.suspend()
        access.pauseAll()
        monitoringTask?.cancel()
        await monitoringTask?.value
        await monitorRestart?.value
        monitoringTask = nil
        defer {
            projects.resume()
            isClearingHistory = false
            startMonitoring(projects: projects, access: access)
        }
        await projects.waitUntilIdle()
        let repository = try await SQLiteUsageRepository.open()
        try await repository.clearHistory()
        projectRevision += 1
        history.removeAll()
        calendars.removeAll()
        status.removeAll()
        for provider in ProviderID.allCases { UserDefaults.standard.removeObject(forKey: "historyImportDate." + provider.rawValue) }
        projects.historyWasCleared()
        await WidgetSnapshotPublisher.shared.clearProjects()
    }

    func projectCorrectionsDidChange() async {
        projectRevision += 1
        calendars.removeAll()
        guard let repository = try? await SQLiteUsageRepository.open() else { return }
        for source in Source.allCases {
            guard let provider = source.providerID else { continue }
            try? await reload(provider: provider, from: repository)
        }
    }

    private func refresh(_ collectors: [Collector], repository: SQLiteUsageRepository,
                         projects: ProjectAnalyticsModel, access: ProviderAccess) async {
        // Show saved data while the first scan is still checking the transcripts.
        for collector in collectors where history[collector.adapter.providerID] == nil {
            try? await reload(provider: collector.adapter.providerID, from: repository)
        }
        for collector in collectors {
            guard !Task.isCancelled else { return }
            await refresh(collector, repository: repository, projects: projects, access: access)
        }
    }

    private func refresh(_ collector: Collector, repository: SQLiteUsageRepository, projects: ProjectAnalyticsModel,
                         access: ProviderAccess) async {
        let provider = collector.adapter.providerID
        var result = ImportStatus()
        do {
            let home = try access.importHome(for: provider, defaultHome: collector.home)
            if let home {
                defer { if home.scoped { home.url.stopAccessingSecurityScopedResource() } }
                if let gemini = collector.adapter as? GeminiCLIImporter, home.scoped {
                    result.report = try await gemini.runSelectedFolder(home.url, repository: repository)
                } else {
                    result.report = try await collector.adapter.run(home: home.url, repository: repository, progress: { _ in })
                }
                result.checkedAt = .now
            }
        } catch {
            result.message = (error as? CocoaError)?.code == .fileReadNoPermission
                ? "Folder access is unavailable. Choose the folder again in Settings."
                : "Could not finish checking local usage. Tokenly will retry automatically."
        }

        guard !Task.isCancelled else { return }
        // Earlier file transactions can succeed even if a later file fails.
        let now = Date.now
        let count = try? await repository.recordCount(for: provider, through: now)
        let attributionChanged = result.report?.projectMetadataChanged == true
        projects.historyDidUpdate(provider: provider, count: count, attributionChanged: attributionChanged)
        do {
            try await reload(provider: provider, from: repository,
                             now: now, count: count, force: attributionChanged)
        } catch {
            result.message = "Could not read recorded usage. Tokenly will retry automatically."
        }
        if let date = result.checkedAt, (result.report?.inserted ?? 0) > 0 {
            UserDefaults.standard.set(date, forKey: "historyImportDate." + provider.rawValue)
            onActiveTranscriptActivity?([provider])
        } else if (result.report?.incompleteFiles ?? 0) > 0 {
            onActiveTranscriptActivity?([provider])
        }
        status[provider] = result
    }

    private func reload(provider: ProviderID, from repository: SQLiteUsageRepository,
                        now: Date = .now, count: Int? = nil, force: Bool = false) async throws {
        let revision = projectRevision
        let calendar = Calendar.current
        let previous = history[provider]?.periods[.allTime]
        let total: Int
        if let count { total = count } else { total = try await repository.recordCount(for: provider, through: now) }
        guard force || previous?.requests != total || previous?.today != calendar.startOfDay(for: now)
                || calendars[provider] != calendar else { return }

        let overview = try await RecordedOverview.load(from: repository, provider: provider, now: now, calendar: calendar)
        guard revision == projectRevision else { return }
        history[provider] = overview
        calendars[provider] = calendar
    }
}
