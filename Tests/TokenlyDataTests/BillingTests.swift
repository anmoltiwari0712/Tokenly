import CryptoKit
import Foundation
import Testing
@testable import TokenlyData

struct BillingTests {
    @Test func verifiesSignedManifestRejectsTamperingAndAppliesPrefixAndCustomRates() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicBase64 = key.publicKey.rawRepresentation.base64EncodedString()
        var manifest = SchemaManifest.bundled
        manifest.models["gpt-7-next"] = ModelRateRule("4", "0.20", "20", write: "5")
        let payload = try JSONEncoder().encode(manifest)
        let signature = try key.signature(for: payload)
        let envelope = SignedManifestEnvelope(
            payloadBase64: payload.base64EncodedString(),
            signatureBase64: signature.base64EncodedString()
        )
        let verified = try envelope.verify(using: publicBase64)
        #expect(verified.models["gpt-7-next"]?.fresh == 4)

        let tampered = SignedManifestEnvelope(
            payloadBase64: payload.base64EncodedString(),
            signatureBase64: Data(repeating: 0, count: 64).base64EncodedString()
        )
        #expect(throws: ManifestValidationError.self) {
            try tampered.verify(using: publicBase64)
        }

        // Prefix fallback should price dated snapshot names automatically.
        let datedSonnet = UsageRecord(
            providerID: .claudeCode, modelID: "claude-sonnet-4-6-20261201",
            projectID: nil, sessionID: nil, requestID: "sonnet-snapshot",
            timestamp: .now,
            tokens: TokenCounts(freshInput: 1_000_000, cachedInput: 0, cacheCreation: 0, output: 0, reasoning: nil),
            estimatedCost: nil, actualCost: nil, sourceID: "fixture", reliability: .verified
        )
        #expect(PricingCatalog.estimate(datedSonnet)?.amount == 3)

        // Custom user overrides take priority over bundled rates and clear cleanly.
        PricingCatalog.applyCustomRates(["claude-sonnet-4-6": ModelRateRule("10", "1", "30", write: "12.5")])
        defer { PricingCatalog.applyCustomRates([:]) }
        #expect(PricingCatalog.estimate(datedSonnet)?.amount == 10)
    }
    @Test func acceptsOnlyReadOnlyAntigravityCreditReplies() throws {
        let json = #"{"status":"SUCCESS","num_turns":0,"command":{"name":"credits","data":{"remaining_credits":0,"upgrade_uri":"https://example.invalid"}}}"#
        #expect(try AntigravityQuotaClient.decodeCredits(Data(json.utf8)) == 0)
        #expect(throws: AntigravityQuotaClient.Failure.self) {
            try AntigravityQuotaClient.decodeCredits(Data(json.replacingOccurrences(of: #"num_turns":0"#, with: #"num_turns":1"#).utf8))
        }
    }

    @Test func comparesPlanPriceOnlyWithMatchingCurrencyAndProviderCoverage() throws {
        let plan = TrackedSubscription(provider: .codex, name: "Fixture", amount: 20, currencyCode: "USD",
                                       cadence: .monthly, renewal: nil)
        let annual = TrackedSubscription(provider: .codex, name: "Annual", amount: 240, currencyCode: "USD",
                                         cadence: .yearly, renewal: nil)
        let free = TrackedSubscription(provider: .codex, name: "Free", amount: 0, currencyCode: "USD",
                                        cadence: .monthly, renewal: nil)
        let otherCurrency = TrackedSubscription(provider: .codex, name: "Local", amount: 20, currencyCode: "INR",
                                                 cadence: .monthly, renewal: nil)
        let request = UsageRecord(providerID: .codex, modelID: nil, projectID: nil, sessionID: nil,
            requestID: "value", timestamp: .now, tokens: TokenCounts(freshInput: nil, cachedInput: nil,
                cacheCreation: nil, output: nil, reasoning: nil),
            estimatedCost: UsageCost(amount: Decimal(string: "148.60")!, currencyCode: "USD"),
            actualCost: nil, sourceID: "fixture", reliability: .verified)
        var totals = UsageTotals()
        try totals.add(request)
        #expect(plan.annualAmount == 240)
        #expect(annual.monthlyAmount == 20)
        #expect(FinanceUsage.valueMultiple(for: plan, totals: totals, plansForProvider: 1) == Decimal(string: "7.43"))
        #expect(FinanceUsage.valueMultiple(for: plan, totals: totals, plansForProvider: 2) == nil)
        #expect(FinanceUsage.valueMultiple(for: free, totals: totals, plansForProvider: 1) == nil)
        #expect(FinanceUsage.valueMultiple(for: otherCurrency, totals: totals, plansForProvider: 1) == nil)
    }

    @Test func pricesDisjointBucketsCacheSavingsAndKeepsActualAmountsSeparate() throws {
        let priced = record(model: "gpt-6.2-sol", tokens: TokenCounts(
            freshInput: 1_000_000, cachedInput: 1_000_000, cacheCreation: 1_000_000,
            output: 1_000_000, reasoning: 500_000))
        var totals = UsageTotals()
        try totals.add(priced, includeCatalogEstimate: true)
        try totals.add(record(model: "unknown-model", tokens: priced.tokens), includeCatalogEstimate: true)
        #expect(totals.estimatedCosts["USD"]?.amount == Decimal(string: "14.60"))
        #expect(totals.cacheSavings["USD"]?.amount == Decimal(string: "1.90"))
        #expect(totals.estimatedCosts["USD"]?.recordedRequests == 1)
        #expect(totals.actualCosts["INR"]?.amount == 14)
        #expect(totals.requestCount == 2)

        let missing = record(model: "gpt-6.2-sol", tokens: TokenCounts(
            freshInput: 8, cachedInput: nil, cacheCreation: 0, output: 3, reasoning: nil))
        #expect(PricingCatalog.estimate(missing) == nil)
    }

    @Test func projectCostsUseEffectiveAttributionAndKeepBillingPeriodsSeparate() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = try await SQLiteUsageRepository.open(file: folder.appendingPathComponent("usage.sqlite"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 26)))
        let workspace = folder.appendingPathComponent("Source")
        let target = try await repository.createProject(at: folder.appendingPathComponent("Destination"))
        let source = ImportSource(providerID: .codex, sourceID: "fixture")
        let items = [(id: "new", days: -1, project: workspace.path), (id: "old", days: -90, project: nil)]
        let records = try items.map { item in
            let stamp = try #require(calendar.date(byAdding: .day, value: item.days, to: now))
            return UsageRecord(providerID: .codex, modelID: "gpt-6.2-sol", projectID: item.project,
                sessionID: nil, requestID: item.id, timestamp: stamp,
                tokens: TokenCounts(freshInput: 1_000_000, cachedInput: 0, cacheCreation: 0, output: 0, reasoning: nil),
                estimatedCost: nil, actualCost: nil, sourceID: source.sourceID, reliability: .verified)
        }
        _ = try await repository.ingest(UsageImportBatch(source: source, expectedCheckpoint: nil,
            nextCheckpoint: ImportCheckpoint(sourceVersion: "fixture", position: 2), records: records))
        let sourceProject = try await repository.createProject(at: workspace)
        try await repository.mergeProject(sourceProject, into: target)
        let start = try #require(calendar.date(byAdding: .day, value: -7, to: now))
        let report = try await repository.financeUsage(starting: start, through: now, calendar: calendar, provider: .codex)
        #expect(report.projects[.project(target)]?.knownTokens == 1_000_000)
        #expect(report.projects[.project(target)]?.estimatedCosts["USD"]?.amount == 2)
        #expect(report.selectedRange.estimatedCosts["USD"]?.amount == 2)
        #expect(report.selectedRange.actualCosts.isEmpty)
        #expect(report.monthly[.codex]?.requestCount == 1)
        #expect(report.yearly[.codex]?.requestCount == 2)
        let filtered = try await repository.financeUsage(starting: nil, through: now, calendar: calendar, provider: .claudeCode)
        #expect(filtered.projects.isEmpty)
        #expect(filtered.monthly[.codex]?.requestCount == 1)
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
