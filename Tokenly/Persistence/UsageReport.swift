import Foundation

struct UsageReportRange: Sendable {
    let selected: DateInterval
    let previous: DateInterval
    let calendar: Calendar

    init?(from start: Date, through lastDay: Date, calendar: Calendar = .current) {
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: lastDay)
        guard first <= last, let end = calendar.date(byAdding: .day, value: 1, to: last),
              let count = calendar.dateComponents([.day], from: first, to: last).day,
              let previousStart = calendar.date(byAdding: .day, value: -(count + 1), to: first),
              previousStart < first else { return nil }
        selected = DateInterval(start: first, end: end)
        previous = DateInterval(start: previousStart, end: first)
        self.calendar = calendar
    }

    func label(for interval: DateInterval) -> String {
        let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted, calendar: calendar, timeZone: calendar.timeZone)
        return last == interval.start ? interval.start.formatted(style) :
            "\(interval.start.formatted(style)) – \(last.formatted(style))"
    }
}

struct UsageReportPeriod: Sendable {
    let interval: DateInterval
    private(set) var usage = ProjectUsage()
    private(set) var days: [Date: ProjectUsage] = [:]
    private(set) var providers: [ProviderID: ProjectUsage] = [:]

    mutating func add(_ record: UsageRecord, calendar: Calendar) throws {
        try usage.add(record)
        let day = calendar.startOfDay(for: record.timestamp)
        try days[day, default: ProjectUsage()].add(record)
        try providers[record.providerID, default: ProjectUsage()].add(record)
    }

    var sortedProviders: [ProviderID] {
        providers.keys.sorted {
            let lhs = providers[$0]?.totals.knownTokens ?? -1
            let rhs = providers[$1]?.totals.knownTokens ?? -1
            return lhs == rhs ? $0.rawValue < $1.rawValue : lhs > rhs
        }
    }
}

struct UsageReportInsights: Sendable {
    struct Project: Sendable {
        let name: String
        let tokens: Int64
    }

    struct Session: Identifiable, Sendable {
        let provider: ProviderID
        let last: Date
        let currency: String
        let estimated: CurrencyTotal
        let requests: Int

        var id: String { currency }
    }

    var topProject: Project?
    var sessions: [Session] = []

    static func build(projects: [ProjectSelection: ProjectUsage], sessions: [ProjectSessionKey: ProjectSessionReport],
                      catalog: ProjectCatalog) -> Self {
        let projectsByName = catalog.projects.filter { $0.mergedInto == nil }.compactMap { project -> Project? in
            guard let tokens = projects[.project(project.id)]?.totals.knownTokens, tokens > 0 else { return nil }
            return Project(name: project.name, tokens: tokens)
        }
        let top = projectsByName.sorted {
            $0.tokens == $1.tokens ? $0.name < $1.name : $0.tokens > $1.tokens
        }.first

        var byCurrency: [String: Session] = [:]
        for session in sessions.values {
            for (currency, estimate) in session.usage.totals.estimatedCosts where estimate.amount > 0 {
                let candidate = Session(provider: session.id.provider, last: session.last, currency: currency,
                                        estimated: estimate, requests: session.usage.totals.requestCount)
                if let best = byCurrency[currency] {
                    // Break ties using published fields so the result is independent of record ordering.
                    let candidateKey = (candidate.estimated.amount, candidate.last, candidate.provider.rawValue,
                                        candidate.estimated.recordedRequests, candidate.requests)
                    let bestKey = (best.estimated.amount, best.last, best.provider.rawValue,
                                   best.estimated.recordedRequests, best.requests)
                    guard candidateKey > bestKey else { continue }
                }
                byCurrency[currency] = candidate
            }
        }
        return Self(topProject: top, sessions: byCurrency.values.sorted { $0.currency < $1.currency })
    }

    static func limits(in snapshot: QuotaSnapshot, at now: Date) -> [(provider: ProviderID, window: QuotaWindow)] {
        snapshot.providers.flatMap { quota in
            quota.windows.compactMap { window in
                let status = quota.status(for: window, at: now)
                return status == .nearLimit || status == .exhausted ? (quota.id, window) : nil
            }
        }.sorted { lhs, rhs in
            (lhs.1.remainingPercent, lhs.0.rawValue, lhs.1.title) < (rhs.1.remainingPercent, rhs.0.rawValue, rhs.1.title)
        }
    }
}

struct UsageReport: Sendable {
    let range: UsageReportRange
    let provider: ProviderID?
    let observedAt: Date
    let current: UsageReportPeriod
    let previous: UsageReportPeriod
    let insights: UsageReportInsights

    var includesToday: Bool { range.calendar.isDate(observedAt, inSameDayAs: current.interval.end.addingTimeInterval(-1)) }

    var tokenChange: Double? {
        guard !includesToday, current.usage.incompleteRequests == 0, previous.usage.incompleteRequests == 0,
              let currentCount = current.usage.totals.knownTokens,
              let priorCount = previous.usage.totals.knownTokens, priorCount > 0 else { return nil }
        return Double(currentCount - priorCount) / Double(priorCount)
    }

    var recordedCacheShare: Double? {
        let totals = current.usage.totals
        guard let cached = totals.cachedInput.value, let input = totals.knownInputTokens, input > 0 else { return nil }
        return Double(cached) / Double(input)
    }
}
