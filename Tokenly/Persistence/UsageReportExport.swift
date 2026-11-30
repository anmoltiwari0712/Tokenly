import Foundation

private struct UsageReportExportRow: Encodable {
    struct Cost: Encodable {
        let currency: String
        let amount: Decimal
        let recordedRequests: Int
    }

    let period: String
    let grouping: String
    let date: String?
    let provider: ProviderID?
    let usage: ProjectUsage

    var totals: UsageTotals { usage.totals }
    var amounts: (estimated: [Cost], actual: [Cost]) {
        (Self.costs(totals.estimatedCosts), Self.costs(totals.actualCosts))
    }

    private static func costs(_ totals: [String: CurrencyTotal]) -> [Cost] {
        totals.sorted { $0.key < $1.key }.map {
            Cost(currency: $0.key, amount: $0.value.amount, recordedRequests: $0.value.recordedRequests)
        }
    }

    enum CodingKeys: String, CodingKey {
        case period, grouping, date, provider, requests, incompleteRequests, knownTokens, knownInputTokens,
             freshInput, cachedInput, cacheCreation, output, reasoning, estimatedCosts, actualCosts
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(period, forKey: .period)
        try container.encode(grouping, forKey: .grouping)
        try container.encode(date, forKey: .date)
        try container.encode(provider, forKey: .provider)
        try container.encode(totals.requestCount, forKey: .requests)
        try container.encode(usage.incompleteRequests, forKey: .incompleteRequests)
        try container.encode(totals.knownTokens, forKey: .knownTokens)
        try container.encode(totals.knownInputTokens, forKey: .knownInputTokens)
        try container.encode(totals.freshInput, forKey: .freshInput)
        try container.encode(totals.cachedInput, forKey: .cachedInput)
        try container.encode(totals.cacheCreation, forKey: .cacheCreation)
        try container.encode(totals.output, forKey: .output)
        try container.encode(totals.reasoning, forKey: .reasoning)
        try container.encode(amounts.estimated, forKey: .estimatedCosts)
        try container.encode(amounts.actual, forKey: .actualCosts)
    }
}

extension UsageReport {
    private var exportRows: [UsageReportExportRow] {
        [("current", current), ("previous", previous)].flatMap { name, period in
            [UsageReportExportRow(period: name, grouping: "total", date: nil, provider: provider, usage: period.usage)]
                + period.days.sorted { $0.key < $1.key }.map { date, usage in
                    UsageReportExportRow(period: name, grouping: "day", date: exportDay(date), provider: provider, usage: usage)
                }
                + period.sortedProviders.compactMap { provider in
                    period.providers[provider].map { usage in
                        UsageReportExportRow(period: name, grouping: "provider", date: nil, provider: provider, usage: usage)
                    }
                }
        }
    }

    func jsonExport() throws -> Data {
        struct Export: Encodable {
            let version = 1
            let observedAt: Date
            let timeZone: String
            let currentStart: String
            let currentEndExclusive: String
            let previousStart: String
            let previousEndExclusive: String
            let rows: [UsageReportExportRow]
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Export(observedAt: observedAt, timeZone: range.calendar.timeZone.identifier,
            currentStart: exportDay(current.interval.start), currentEndExclusive: exportDay(current.interval.end),
            previousStart: exportDay(previous.interval.start), previousEndExclusive: exportDay(previous.interval.end),
            rows: exportRows))
    }

    func csvExport() -> Data {
        let rows = exportRows
        let currencies = Set(rows.flatMap { Array($0.totals.estimatedCosts.keys) + Array($0.totals.actualCosts.keys) }).sorted()
        let header = ["period", "grouping", "start", "end_exclusive", "date", "time_zone", "observed_at", "provider",
                      "requests", "incomplete_requests", "known_tokens", "known_input_tokens",
                      "fresh_input", "fresh_input_requests", "cached_input", "cached_input_requests",
                      "cache_creation", "cache_creation_requests", "output", "output_requests", "reasoning", "reasoning_requests"]
            + currencies.flatMap { ["estimated_\($0)", "estimated_\($0)_requests", "actual_\($0)", "actual_\($0)_requests"] }
        let observed = observedAt.ISO8601Format()
        var lines = [header.joined(separator: ",")]
        for row in rows {
            let interval = row.period == "current" ? current.interval : previous.interval
            let totals = row.totals
            var values = [row.period, row.grouping, exportDay(interval.start), exportDay(interval.end), row.date ?? "",
                          range.calendar.timeZone.identifier, observed, row.provider?.rawValue ?? "",
                          String(totals.requestCount), String(row.usage.incompleteRequests),
                          totals.knownTokens.map(String.init) ?? "", totals.knownInputTokens.map(String.init) ?? ""]
            for count in [totals.freshInput, totals.cachedInput, totals.cacheCreation, totals.output, totals.reasoning] {
                values += [count.value.map(String.init) ?? "", String(count.recordedRequests)]
            }
            for currency in currencies {
                for cost in [totals.estimatedCosts[currency], totals.actualCosts[currency]] {
                    values += [cost.map { NSDecimalNumber(decimal: $0.amount).stringValue } ?? "",
                               String(cost?.recordedRequests ?? 0)]
                }
            }
            lines.append(values.map(Self.csvField).joined(separator: ","))
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private func exportDay(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: range.calendar.timeZone)
            .year().month().day().dateSeparator(.dash))
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\r") || value.contains("\n") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

extension UsageTotals {
    static let workspaceCSVColumns = ["Recorded tokens", "Input tokens", "Output tokens", "Responses", "Cached input (%)",
                                      "Est. API value (USD)", "USD-priced responses"]

    var workspaceCSVFields: [String] {
        let cachedShare: String
        if let cached = cachedInput.value, let input = knownInputTokens, input > 0 {
            cachedShare = String(100 * Double(cached) / Double(input))
        } else {
            cachedShare = ""
        }
        let estimate = estimatedCosts["USD"]
        return [knownTokens.map(String.init) ?? "", knownInputTokens.map(String.init) ?? "",
                output.value.map(String.init) ?? "", String(requestCount), cachedShare,
                estimate.map { NSDecimalNumber(decimal: $0.amount).stringValue } ?? "",
                String(estimate?.recordedRequests ?? 0)]
    }
}
