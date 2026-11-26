import Foundation
import Observation

struct RecordedOverview: Sendable {
    struct Period: Sendable {
        let tokens: Int
        let requests: Int
        let estimatedCosts: [String: CurrencyTotal]
        let actualCosts: [String: CurrencyTotal]
        let hasIncompleteUsage: Bool
        let projects: Int
        let topModel: String?
        let topProject: String?
        let buckets: [OverviewBucket]
        let start: Date
        let today: Date

        var dateLabel: String {
            if start == today { return today.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }
            return (start..<today).formatted(.interval.year().month(.abbreviated).day())
        }
    }

    let periods: [OverviewRange: Period]
    var hasRecords: Bool { (periods[.allTime]?.requests ?? 0) > 0 }

    static func load(from repository: SQLiteUsageRepository, provider: ProviderID,
                     now: Date = .now, calendar: Calendar = .current) async throws -> Self {
        let history = try await repository.projectHistory(for: provider)
        let records = history.records.filter { $0.timestamp <= now }
        let names = Dictionary(uniqueKeysWithValues: history.catalog.projects.map { ($0.id.uuidString, $0.name) })
        let today = calendar.startOfDay(for: now)
        let end = calendar.dateInterval(of: .day, for: now)?.end ?? today
        var periods: [OverviewRange: Period] = [:]

        for range in OverviewRange.allCases {
            let start = range == .allTime
                ? records.first.map { calendar.startOfDay(for: $0.timestamp) } ?? today
                : calendar.date(byAdding: .day, value: 1 - range.dayCount, to: today).map { calendar.startOfDay(for: $0) } ?? today
            let boundaries = Self.boundaries(from: start, to: end, range: range, calendar: calendar)
            var bucketCounts = Array(repeating: 0, count: max(0, boundaries.count - 1))
            var bucket = 0
            var totals = UsageTotals()
            var hasIncompleteUsage = false
            var models: [String: Int] = [:]
            var projects: [String: Int] = [:]
            for record in records where record.timestamp >= start {
                try Task.checkCancellation()
                var usage = UsageTotals()
                try usage.add(record)
                try totals.add(record, includeCatalogEstimate: true)
                if record.reliability == .incomplete { hasIncompleteUsage = true }
                let count = Int(usage.knownTokens ?? 0)
                if let model = record.modelID { models[model, default: 0] += count }
                if case .project(let id) = history.catalog.selection(for: record) {
                    projects[id.uuidString, default: 0] += count
                }
                while bucket + 1 < boundaries.count && boundaries[bucket + 1] <= record.timestamp { bucket += 1 }
                if bucket < bucketCounts.count { bucketCounts[bucket] += count }
            }
            let buckets = bucketCounts.indices.map {
                OverviewBucket(id: $0, start: boundaries[$0], end: boundaries[$0 + 1], tokens: bucketCounts[$0])
            }
            periods[range] = Period(tokens: Int(totals.knownTokens ?? 0), requests: totals.requestCount,
                                    estimatedCosts: totals.estimatedCosts, actualCosts: totals.actualCosts,
                                    hasIncompleteUsage: hasIncompleteUsage,
                                    projects: projects.count, topModel: top(models),
                                    topProject: top(projects).flatMap { names[$0] },
                                    buckets: buckets, start: start, today: today)
        }
        return Self(periods: periods)
    }

    private static func boundaries(from start: Date, to end: Date, range: OverviewRange, calendar: Calendar) -> [Date] {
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

    private static func top(_ values: [String: Int]) -> String? {
        values.max { a, b in a.value == b.value ? a.key > b.key : a.value < b.value }?.key
    }
}

@MainActor @Observable
final class UsageOverviewModel {
    enum Source: String, CaseIterable {
        case demo = "Demo"
        case codex = "Codex"
        case claudeCode = "Claude Code"
        case antigravity = "Antigravity"
        case geminiCLI = "Gemini CLI"

        var providerID: ProviderID? {
            switch self {
            case .demo: nil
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

    private var selectedSource: Source?
    private var sourceWithHistory: Source?
    var source: Source {
        get { selectedSource ?? sourceWithHistory ?? .codex }
        set { selectedSource = newValue }
    }

    var overview: RecordedOverview? { source.providerID.flatMap { history[$0] } }
    var importStatus: ImportStatus? { source.providerID.flatMap { status[$0] } }

    func recordedUsage(for provider: ProviderID, range: OverviewRange = .allTime) -> RecordedOverview.Period? {
        history[provider]?.periods[range]
    }

    func importStatus(for provider: ProviderID) -> ImportStatus? {
        status[provider]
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
    private(set) var isClearingHistory = false

    private struct Collector {
        let source: Source
        let adapter: any HistoricalUsageAdapter
        let home: URL
    }

    func startMonitoring(projects: ProjectAnalyticsModel, access: ProviderAccess) {
        guard monitoringTask == nil else { return }
        monitoringTask = Task { [weak self] in
            let collectors: [Collector] = [
                Collector(source: .codex, adapter: CodexImporter(), home: CodexImporter.defaultHome()),
                Collector(source: .claudeCode, adapter: ClaudeCodeImporter(), home: ClaudeCodeImporter.defaultHome()),
                Collector(source: .antigravity, adapter: AntigravityImporter(), home: AntigravityImporter.defaultHome()),
                Collector(source: .geminiCLI, adapter: GeminiCLIImporter(), home: GeminiCLIImporter.defaultHome())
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
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
            }
        }
    }

    func refreshMonitoring(projects: ProjectAnalyticsModel, access: ProviderAccess) {
        guard !isClearingHistory else { return }
        let previous = monitoringTask
        previous?.cancel()
        guard monitorRestart == nil else { return }
        monitorRestart = Task {
            await previous?.value
            monitoringTask = nil
            monitorRestart = nil
            if !isClearingHistory { startMonitoring(projects: projects, access: access) }
        }
    }

    func clearHistory(projects: ProjectAnalyticsModel, access: ProviderAccess) async throws {
        guard !isClearingHistory else { return }
        isClearingHistory = true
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
        sourceWithHistory = nil
        projects.historyWasCleared()
        await WidgetSnapshotPublisher.shared.clearProjects()
    }

    func projectCorrectionsDidChange() async {
        projectRevision += 1
        calendars.removeAll()
        guard let repository = try? await SQLiteUsageRepository.open() else { return }
        for source in Source.allCases {
            guard let provider = source.providerID else { continue }
            try? await reload(source, provider: provider, from: repository)
        }
    }

    private func refresh(_ collectors: [Collector], repository: SQLiteUsageRepository,
                         projects: ProjectAnalyticsModel, access: ProviderAccess) async {
        // Show saved data while the first scan is still checking the transcripts.
        for collector in collectors where history[collector.adapter.providerID] == nil {
            try? await reload(collector.source, provider: collector.adapter.providerID, from: repository)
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
            try await reload(collector.source, provider: provider, from: repository,
                             now: now, count: count, force: attributionChanged)
        } catch {
            result.message = "Could not read recorded usage. Tokenly will retry automatically."
        }
        status[provider] = result
    }

    private func reload(_ source: Source, provider: ProviderID, from repository: SQLiteUsageRepository,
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
        if sourceWithHistory == nil && overview.hasRecords { sourceWithHistory = source }
    }
}
