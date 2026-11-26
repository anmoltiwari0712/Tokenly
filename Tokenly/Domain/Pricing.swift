import Foundation

enum PricingCatalog {
    static let version = "2026-11-26.1"

    private struct Rate {
        let fresh: Decimal
        let cached: Decimal
        let output: Decimal
        let assumedWrite: Decimal?

        init(_ fresh: String, _ cached: String, _ output: String, write: String? = nil) {
            let locale = Locale(identifier: "en_US_POSIX")
            self.fresh = Decimal(string: fresh, locale: locale)!
            self.cached = Decimal(string: cached, locale: locale)!
            self.output = Decimal(string: output, locale: locale)!
            assumedWrite = write.flatMap { Decimal(string: $0, locale: locale) }
        }
    }

    // USD per million text tokens at the published standard baseline.
    private static let rates: [String: Rate] = [
        "gpt-6.2-sol": Rate("2", "0.10", "10", write: "2.50"),
        "gpt-6.2-astra": Rate("8", "0.40", "40", write: "10"),
        "gpt-6.1-sol": Rate("2", "0.10", "10", write: "2.50"),
        "claude-opus-4-6": Rate("5", "0.50", "25", write: "6.25"),
        "claude-sonnet-4-6": Rate("3", "0.30", "15", write: "3.75"),
        "claude-haiku-4-5-20251001": Rate("1", "0.10", "5", write: "1.25"),
        "gemini-3-flash-preview": Rate("0.50", "0.05", "3"),
        "gemini-2.5-flash": Rate("0.30", "0.03", "2.50")
    ]

    static func estimate(_ record: UsageRecord) -> UsageCost? {
        guard let model = record.modelID?.lowercased(),
              let fresh = record.tokens.freshInput, let cached = record.tokens.cachedInput,
              let output = record.tokens.output else { return nil }
        let rate: Rate?
        switch (record.providerID, model) {
        case (.antigravity, "gemini-3.8-flash-medium"), (.antigravity, "gemini-3.8-flash-high"),
             (.antigravity, "gemini-3.8-flash"), (.geminiCLI, "gemini-3.8-flash"):
            // The catalog compares historical usage at the November 2026 published baseline.
            rate = Rate("0.75", "0.075", "3.75")
        case (.antigravity, "claude-opus-4-6-thinking"):
            rate = rates["claude-opus-4-6"]
        default:
            rate = rates[model]
        }
        guard let rate else { return nil }
        let write = record.tokens.cacheCreation
        // Claude Code reports cache writes separately. A missing bucket makes its estimate unavailable.
        if record.providerID == .claudeCode && write == nil { return nil }
        if let write, write > 0, rate.assumedWrite == nil { return nil }
        let dollars = (
            Decimal(fresh) * rate.fresh + Decimal(cached) * rate.cached
            + Decimal(write ?? 0) * (rate.assumedWrite ?? 0) + Decimal(output) * rate.output
        ) / 1_000_000
        return UsageCost(amount: dollars, currencyCode: "USD")
    }
}
