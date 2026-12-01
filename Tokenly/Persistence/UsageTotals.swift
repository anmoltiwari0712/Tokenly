import Foundation

struct TokenTotal: Equatable, Encodable, Sendable {
    private(set) var value: Int64?
    private(set) var recordedRequests = 0

    fileprivate mutating func add(_ count: Int64?) throws {
        guard let count else { return }
        let (sum, overflow) = (value ?? 0).addingReportingOverflow(count)
        guard !overflow else { throw UsageStoreError.numericOverflow }
        value = sum
        recordedRequests += 1
    }
}

struct CurrencyTotal: Equatable, Sendable {
    fileprivate(set) var amount: Decimal = 0
    fileprivate(set) var recordedRequests = 0
}

struct UsageTotals: Equatable, Sendable {
    private(set) var requestCount = 0
    private(set) var freshInput = TokenTotal()
    private(set) var cachedInput = TokenTotal()
    private(set) var cacheCreation = TokenTotal()
    private(set) var output = TokenTotal()
    private(set) var reasoning = TokenTotal()
    private(set) var knownTokens: Int64?
    private(set) var estimatedCosts: [String: CurrencyTotal] = [:]
    private(set) var cacheSavings: [String: CurrencyTotal] = [:]
    private(set) var actualCosts: [String: CurrencyTotal] = [:]

    var pricedRequests: Int { estimatedCosts.values.reduce(0) { $0 + $1.recordedRequests } }

    var knownInputTokens: Int64? {
        guard freshInput.value != nil || cachedInput.value != nil || cacheCreation.value != nil else { return nil }
        return knownTokens.map { $0 - (output.value ?? 0) }
    }

    mutating func add(_ record: UsageRecord, includeCatalogEstimate: Bool = false) throws {
        let counts = record.tokens
        try freshInput.add(counts.freshInput)
        try cachedInput.add(counts.cachedInput)
        try cacheCreation.add(counts.cacheCreation)
        try output.add(counts.output)
        try reasoning.add(counts.reasoning)

        // Reasoning is a subset of output and must never increase the total.
        let additiveCounts = [freshInput.value, cachedInput.value, cacheCreation.value, output.value].compactMap { $0 }
        let subtotal = try additiveCounts.reduce(Int64(0)) { total, count in
            let (sum, overflow) = total.addingReportingOverflow(count)
            guard !overflow else { throw UsageStoreError.numericOverflow }
            return sum
        }
        knownTokens = additiveCounts.isEmpty ? nil : subtotal

        let estimate = record.estimatedCost ?? (includeCatalogEstimate ? PricingCatalog.estimate(record) : nil)
        try Self.add(estimate, to: &estimatedCosts)
        if includeCatalogEstimate {
            try Self.add(PricingCatalog.cacheSavings(record), to: &cacheSavings)
        }
        try Self.add(record.actualCost, to: &actualCosts)
        requestCount += 1
    }

    private static func add(_ cost: UsageCost?, to totals: inout [String: CurrencyTotal]) throws {
        guard let cost else { return }
        var total = totals[cost.currencyCode, default: CurrencyTotal()]
        var previous = total.amount
        var amount = cost.amount
        guard NSDecimalAdd(&total.amount, &previous, &amount, .plain) == .noError else {
            throw UsageStoreError.numericOverflow
        }
        total.recordedRequests += 1
        totals[cost.currencyCode] = total
    }
}

struct FinanceUsage: Sendable {
    var selectedRange = UsageTotals()
    var projects: [ProjectSelection: UsageTotals] = [:]
    var projectNames: [UUID: String] = [:]
    var monthly: [ProviderID: UsageTotals] = [:]
    var yearly: [ProviderID: UsageTotals] = [:]

    func totals(for plan: TrackedSubscription) -> UsageTotals? {
        guard let provider = plan.provider else { return nil }
        return plan.cadence == .monthly ? monthly[provider] : yearly[provider]
    }

    static func valueMultiple(for plan: TrackedSubscription, totals: UsageTotals,
                              plansForProvider: Int) -> Decimal? {
        guard plan.amount > 0, plansForProvider == 1, totals.estimatedCosts.count == 1,
              let estimate = totals.estimatedCosts[plan.currencyCode] else { return nil }
        let multiple = estimate.amount / plan.amount
        return multiple.isNaN ? nil : multiple
    }
}
