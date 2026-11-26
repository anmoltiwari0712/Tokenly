import Foundation

enum OverviewRange: String, CaseIterable, Identifiable, Sendable {
    case today = "Today"
    case week = "7 days"
    case month = "30 days"
    case allTime = "All time"

    var id: Self { self }

    var dayCount: Int {
        switch self {
        case .today: 1
        case .week: 7
        case .month: 30
        case .allTime: 90
        }
    }
}

struct OverviewBucket: Identifiable, Sendable {
    let id: Int
    let start: Date
    let end: Date
    let tokens: Int

    var available = true

    var midpoint: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
}

struct OverviewDemoData {
    struct Summary {
        let tokens: Int
        let activeProviders: Int
        let activeProjects: Int
        let topModel: String?
        let topProject: String?
        let estimatedValueCents: Int
        let apiSpendingCents: Int
    }

    private struct Entry {
        let timestamp: Date
        let provider: String
        let model: String
        let project: String
        let tokens: Int
        let estimatedValueCents: Int
        let apiSpendingCents: Int
    }

    private let entries: [Entry]
    let calendar: Calendar
    let today: Date
    let availableCreditsCents = 1_840

    init(referenceDate: Date = .now, calendar: Calendar = .current) {
        self.calendar = calendar
        let today = calendar.startOfDay(for: referenceDate)
        self.today = today

        let sessions = [
            ("Codex", "GPT-5.1 Codex", "Tokenly"),
            ("Claude Code", "Claude Sonnet 4.5", "Studio"),
            ("Codex", "GPT-5.1 Codex", "Tokenly"),
            ("Antigravity", "Gemini 2.5 Pro", "Tokenly"),
            ("Gemini CLI", "Gemini 2.5 Flash", "API Toolkit")
        ]
        let hours = [0, 8, 9, 11, 13, 14, 16, 19, 21]
        entries = (0..<OverviewRange.allTime.dayCount).flatMap { dayOffset -> [Entry] in
            guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { return [] }
            let volumeDivisor = calendar.isDateInWeekend(day) ? 3 : 1

            return hours.enumerated().compactMap { index, hour in
                guard let timestamp = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                      timestamp <= referenceDate else { return nil }

                let (provider, model, project) = sessions[(dayOffset * 2 + index * 3) % sessions.count]
                let seed = dayOffset * 31 + index * 17
                let tokens = (16_000 + (seed * 8_191) % 97_000) / volumeDivisor
                return Entry(
                    timestamp: timestamp,
                    provider: provider,
                    model: model,
                    project: project,
                    tokens: tokens,
                    estimatedValueCents: max(1, tokens / 7_000),
                    apiSpendingCents: seed.isMultiple(of: 3) ? max(1, tokens / 10_000) : 0
                )
            }
        }
    }

    func startDate(for range: OverviewRange) -> Date {
        calendar.date(byAdding: .day, value: 1 - range.dayCount, to: today)
            .map { calendar.startOfDay(for: $0) } ?? today
    }

    func summary(for range: OverviewRange) -> Summary {
        let start = startDate(for: range)
        let matching = entries.filter { $0.timestamp >= start }

        return Summary(
            tokens: matching.reduce(0) { $0 + $1.tokens },
            activeProviders: Set(matching.map(\.provider)).count,
            activeProjects: Set(matching.map(\.project)).count,
            topModel: topName(in: matching, by: \.model),
            topProject: topName(in: matching, by: \.project),
            estimatedValueCents: matching.reduce(0) { $0 + $1.estimatedValueCents },
            apiSpendingCents: matching.reduce(0) { $0 + $1.apiSpendingCents }
        )
    }

    func buckets(for range: OverviewRange) -> [OverviewBucket] {
        let start = startDate(for: range)
        guard let day = calendar.dateInterval(of: .day, for: today) else { return [] }
        let hourly = range == .today
        let component: Calendar.Component = hourly ? .hour : .day
        let bucketSize = range == .allTime ? 7 : 1
        let count = hourly ? Int((day.duration / 3600).rounded(.up)) : range.dayCount

        func boundary(at offset: Int) -> Date? {
            if offset >= count { return day.end }
            return calendar.date(byAdding: component, value: offset, to: start)
                .map { hourly ? $0 : calendar.startOfDay(for: $0) }
        }

        return stride(from: 0, to: count, by: bucketSize).enumerated().compactMap { index, offset in
            guard let bucketStart = boundary(at: offset), let bucketEnd = boundary(at: offset + bucketSize)
            else { return nil }

            let tokens = entries.reduce(0) { total, entry in
                entry.timestamp >= bucketStart && entry.timestamp < bucketEnd ? total + entry.tokens : total
            }
            return OverviewBucket(id: index, start: bucketStart, end: bucketEnd, tokens: tokens)
        }
    }

    private func topName(in entries: [Entry], by keyPath: KeyPath<Entry, String>) -> String? {
        Dictionary(grouping: entries, by: { $0[keyPath: keyPath] })
            .mapValues { $0.reduce(0) { $0 + $1.tokens } }
            .sorted { first, second in
                first.value == second.value ? first.key < second.key : first.value > second.value
            }
            .first?.key
    }
}
