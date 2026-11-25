import Foundation
import Observation

struct CodexOverview: Sendable {
    struct Period: Sendable {
        let tokens: Int
        let requests: Int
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

    static func load(from repository: any UsageRepository, now: Date = .now, calendar: Calendar = .current) async throws -> Self {
        let records = try await repository.records(matching: UsageQuery(providerID: .codex)).filter { $0.timestamp <= now }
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
            var models: [String: Int] = [:]
            var projects: [String: Int] = [:]
            for record in records where record.timestamp >= start {
                try Task.checkCancellation()
                var usage = UsageTotals()
                try usage.add(record)
                try totals.add(record)
                let count = Int(usage.knownTokens ?? 0)
                if let model = record.modelID { models[model, default: 0] += count }
                if let project = record.projectID { projects[project, default: 0] += count }
                while bucket + 1 < boundaries.count && boundaries[bucket + 1] <= record.timestamp { bucket += 1 }
                if bucket < bucketCounts.count { bucketCounts[bucket] += count }
            }
            let buckets = bucketCounts.indices.map {
                OverviewBucket(id: $0, start: boundaries[$0], end: boundaries[$0 + 1], tokens: bucketCounts[$0])
            }
            periods[range] = Period(tokens: Int(totals.knownTokens ?? 0), requests: totals.requestCount,
                                    projects: projects.count, topModel: top(models),
                                    topProject: top(projects).map { URL(fileURLWithPath: $0).lastPathComponent },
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
final class CodexOverviewModel {
    enum Source: String, CaseIterable { case demo = "Demo", codex = "Codex" }

    var source: Source = .demo
    private(set) var overview: CodexOverview?
    private(set) var report: HistoricalImportReport?
    private(set) var message: String?
    private(set) var isImporting = false
    private var importTask: Task<Void, Never>?
    private var started = false

    func load() async {
        guard !started else { return }
        started = true
        do {
            let repository = try await SQLiteUsageRepository.open()
            let saved = try await CodexOverview.load(from: repository)
            guard !isImporting else { return }
            overview = saved
            if saved.hasRecords { source = .codex }
        } catch is CancellationError {
            started = false
        } catch {
            if !isImporting { message = "Could not read recorded Codex usage." }
        }
    }

    func startImport() {
        guard !isImporting else { return }
        isImporting = true
        report = nil
        message = nil
        importTask = Task {
            defer {
                isImporting = false
                importTask = nil
            }
            do {
                let repository = try await SQLiteUsageRepository.open()
                let result = try await CodexImporter().run(home: CodexImporter.defaultHome(), repository: repository) { report in
                    await self.updateProgress(report)
                }
                report = result
                await reload()
                if result.filesFound == 0 { message = "No readable Codex session rollouts found." }
            } catch is CancellationError {
                await Task { await reload() }.value
                message = "Import cancelled. Completed files are saved."
            } catch {
                await reload()
                message = "The Codex import could not finish. Completed files are saved."
            }
        }
    }

    func cancelImport() { importTask?.cancel() }

    private func updateProgress(_ update: HistoricalImportReport) { report = update }

    private func reload() async {
        do {
            let repository = try await SQLiteUsageRepository.open()
            let saved = try await CodexOverview.load(from: repository)
            overview = saved
            source = .codex
        } catch {
            message = "Could not read recorded Codex usage."
        }
    }
}
