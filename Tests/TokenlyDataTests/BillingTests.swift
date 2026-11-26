import Foundation
import Testing
@testable import TokenlyData

struct BillingTests {
    @Test func pricesDisjointBucketsAndKeepsActualAmountsSeparate() throws {
        let priced = record(model: "gpt-6.2-sol", tokens: TokenCounts(
            freshInput: 1_000_000, cachedInput: 1_000_000, cacheCreation: 1_000_000,
            output: 1_000_000, reasoning: 500_000))
        var totals = UsageTotals()
        try totals.add(priced, includeCatalogEstimate: true)
        try totals.add(record(model: "unknown-model", tokens: priced.tokens), includeCatalogEstimate: true)
        #expect(totals.estimatedCosts["USD"]?.amount == Decimal(string: "14.60"))
        #expect(totals.estimatedCosts["USD"]?.recordedRequests == 1)
        #expect(totals.actualCosts["INR"]?.amount == 14)
        #expect(totals.requestCount == 2)

        let missing = record(model: "gpt-6.2-sol", tokens: TokenCounts(
            freshInput: 8, cachedInput: nil, cacheCreation: 0, output: 3, reasoning: nil))
        #expect(PricingCatalog.estimate(missing) == nil)
    }

    @Test func parsesOnlyCompleteNonoverlappingCostReports() throws {
        let json = """
        {"object":"page","has_more":false,"data":[
          {"object":"bucket","start_time":1730419200,"end_time":1730505600,"results":[
            {"object":"organization.costs.result","amount":{"currency":"usd","value":0.0601}},
            {"object":"organization.costs.result","amount":{"currency":"usd","value":-0.0001}},
            {"object":"organization.costs.result","amount":{"currency":"inr","value":25}}
          ]}
        ]}
        """
        let report = try OpenAICostReport.decode(Data(json.utf8))
        #expect(report.first?.amounts["USD"] == Decimal(string: "0.06"))
        #expect(report.first?.amounts["INR"] == 25)
        #expect(throws: (any Error).self) {
            try OpenAICostReport.decode(Data(json.replacingOccurrences(of: "false", with: "true").utf8))
        }
    }

    @Test func ledgerKeepsPlanPricesAndPaymentsIndependentAcrossReopens() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("ledger.json")
        let store = BillingLedgerStore(file: file)
        let plan = TrackedSubscription(provider: .codex, name: "Fixture Plan", amount: 22, currencyCode: "USD",
                                       cadence: .monthly, renewal: nil)
        let payment = RecordedCharge(kind: .subscription, provider: .codex, amount: 150, currencyCode: "INR", date: .now)
        _ = try await store.save(plan)
        _ = try await store.save(payment)
        _ = try await store.save(payment)
        let reopened = try await BillingLedgerStore(file: file).load()
        #expect(reopened.subscriptions.map(\.amount) == [22])
        #expect(reopened.charges.map(\.amount) == [150])
        #expect(reopened.charges.map(\.currencyCode) == ["INR"])
    }

    private func record(model: String, tokens: TokenCounts) -> UsageRecord {
        UsageRecord(providerID: .codex, modelID: model, projectID: nil, sessionID: nil,
                    requestID: model, timestamp: .now, tokens: tokens, estimatedCost: nil,
                    actualCost: UsageCost(amount: 7, currencyCode: "INR"), sourceID: "fixture", reliability: .verified)
    }
}
