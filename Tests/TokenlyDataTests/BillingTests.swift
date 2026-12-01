import Foundation
import Testing
@testable import TokenlyData

struct BillingTests {
    @Test func normalizesAnthropicFractionalCentsAndSelectsWholeBillingDays() throws {
        let data = Data("""
            {"data":[{"starting_at":"2026-11-25T00:00:00Z","ending_at":"2026-11-26T00:00:00Z",
                      "cost":{"amount":"123.456789","currency":"USD"}}],"has_more":false}
            """.utf8)
        let page = try JSONDecoder().decode(LiveBillingClient.AnthropicPage.self, from: data)
        let buckets = try LiveBillingClient.normalizeAnthropic(page.data)
        let bucket = try #require(buckets.first)
        let report = LiveBillingReport(fetchedAt: .now, coverage: nil, buckets: buckets)
        #expect(report.amounts(starting: bucket.start, through: bucket.end)["USD"] == Decimal(string: "1.23456789"))
        #expect(report.amounts(starting: bucket.start.addingTimeInterval(1), through: bucket.end).isEmpty)
        #expect(throws: LiveBillingError.self) { try LiveBillingClient.normalizeAnthropic(page.data + page.data) }
    }

    @Test func liveCostsRejectPartialAndShiftedDailyBuckets() async throws {
        let now = Date(timeIntervalSince1970: 40 * 86_400)
        for (start, end) in [(864_000, 865_000), (864_001, 950_401)] {
            let client = LiveBillingClient { _, _ in
                Data("""
                    {"object":"page","has_more":false,"data":[{"object":"bucket","start_time":\(start),
                     "end_time":\(end),"results":[]}]}
                    """.utf8)
            }
            await #expect(throws: LiveBillingError.self) {
                try await client.fetch(.openAI, configuration: "synthetic", at: now)
            }
        }
    }

    @Test func decodesGoogleBillingRowsInTableOrderAndRejectsRepeatedDays() throws {
        let data = Data(#"{"rows":[{"f":[{"v":"INR"},{"v":"-0.03"},{"v":"2026-11-25"}]}]}"#.utf8)
        let page = try JSONDecoder().decode(LiveBillingClient.GooglePage.self, from: data)
        let rows = try #require(page.rows)
        let columns = ["currency", "net_cost", "date"]
        let buckets = try LiveBillingClient.normalizeGoogle(rows, columns: columns)
        #expect(buckets.first?.amounts["INR"] == Decimal(string: "-0.03"))
        #expect(throws: LiveBillingError.self) { try LiveBillingClient.normalizeGoogle(rows + rows, columns: columns) }
        #expect(throws: LiveBillingError.self) { try LiveBillingClient.googleTable("example-project./dataset.table") }
    }

    @Test func preservesSavedGoogleOAuthAndLegacyConnections() throws {
        let client = GoogleBillingOAuth.Client(client_id: "fixture.apps.googleusercontent.com", client_secret: nil)
        let session = GoogleBillingOAuth.Session(client: client, refreshToken: "synthetic", table: "fixture-project.billing.daily")
        let stored = try SavedBillingConnection.google(session).storedValue()
        guard case .google(let restored) = try SavedBillingConnection(stored: stored) else {
            Issue.record("Expected a Google account connection")
            return
        }
        #expect(restored.refreshToken == session.refreshToken)
        #expect(restored.table == session.table)
        #expect(restored.client.client_id == client.client_id)

        let legacy = "example-project.billing.daily"
        #expect(try SavedBillingConnection(stored: legacy).storedValue() == legacy)
    }

    @Test func googleLoopbackRejectsUnexpectedStateBeforeAcceptingAuthorization() async throws {
        let callback = try GoogleBillingCallback(state: "expected")
        defer { callback.stop() }
        var events = callback.events.makeAsyncIterator()
        guard case .ready(let port) = try await events.next() else {
            Issue.record("Expected the loopback listener to be ready")
            return
        }
        for (query, status) in [("code=wrong&state=other", 400), ("code=synthetic&state=expected", 200)] {
            let url = try #require(URL(string: "http://127.0.0.1:\(port)/oauth/callback?" + query))
            let (_, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5))
            #expect((response as? HTTPURLResponse)?.statusCode == status)
        }
        guard case .code(let code) = try await events.next() else {
            Issue.record("Expected the matched callback code")
            return
        }
        #expect(code == "synthetic")
    }

    @Test func discoversStandardExportsAndReadsCompleteNetCostsByAccount() async throws {
        let token = "synthetic-token"
        let client = googleExportFixture()
        let accounts = try await client.googleAccounts(token: token)
        let exports = try await client.googleExports(accounts: accounts, token: token,
                                                     now: Date(timeIntervalSince1970: 172_900))
        #expect(exports.count == 2)
        let report = try #require(exports.first?.report)
        #expect(report.buckets.count == 1)
        let day = try #require(report.buckets.first)
        #expect(day.start == Date(timeIntervalSince1970: 86_400))
        #expect(day.chargesBeforeCredits == ["INR": Decimal(string: "1.300001")!, "USD": Decimal(string: "-0.01")!])
        #expect(day.credits == ["INR": Decimal(string: "-0.225")!, "USD": 0])
        #expect(day.amounts == ["INR": Decimal(string: "1.075001")!, "USD": Decimal(string: "-0.01")!])
        #expect(exports.last?.report == nil)
        #expect(exports.last?.status.contains("No standard billing export") == true)
    }

    @Test func leavesDuplicateAndIncompleteGoogleExportsUnavailable() async throws {
        for testCase in ["duplicate", "missing-row", "wrong-account", "oversized"] {
            let client = googleExportFixture(testCase: testCase)
            let accounts = try await client.googleAccounts(token: "synthetic-token")
            let results = try await client.googleExports(accounts: accounts, token: "synthetic-token",
                                                        now: Date(timeIntervalSince1970: 172_900))
            let export = try #require(results.first)
            #expect(export.report == nil)
            #expect(!export.status.isEmpty)
        }
    }

    private func googleExportFixture(testCase: String = "") -> LiveBillingClient {
        LiveBillingClient { request, _ in
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-token")
            let url = try #require(request.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let path = url.path()
            let table = "gcp_billing_export_v1_000001_000002_000003"
            let response: String
            switch path {
            case "/v1/billingAccounts":
                #expect(url.host() == "cloudbilling.googleapis.com")
                response = #"{"billingAccounts":[{"name":"billingAccounts/000001-000002-000003","displayName":"Fixture Cloud"},{"name":"billingAccounts/000004-000005-000006"}]}"#
            case "/v1/billingAccounts/000001-000002-000003/projects":
                response = #"{"projectBillingInfo":[{"projectId":"fixture-project"}]}"#
            case "/v1/billingAccounts/000004-000005-000006/projects":
                response = #"{}"#
            case "/bigquery/v2/projects/fixture-project/datasets":
                #expect(url.host() == "bigquery.googleapis.com")
                response = #"{"datasets":[{"datasetReference":{"datasetId":"billing"}},{"datasetReference":{"datasetId":"other"}}]}"#
            case "/bigquery/v2/projects/fixture-project/datasets/billing/tables":
                response = #"{"tables":[{"tableReference":{"tableId":"gcp_billing_export_resource_v1_000001_000002_000003"},"type":"TABLE"},{"tableReference":{"tableId":"gcp_billing_export_v1_000001_000002_000003"},"type":"TABLE"}]}"#
            case "/bigquery/v2/projects/fixture-project/datasets/other/tables":
                response = testCase == "duplicate"
                    ? #"{"tables":[{"tableReference":{"tableId":"gcp_billing_export_v1_000001_000002_000003"},"type":"TABLE"}]}"#
                    : #"{}"#
            case "/bigquery/v2/projects/fixture-project/datasets/billing/tables/" + table:
                let rowCount = testCase == "oversized" ? 50_001 : 4
                response = """
                    {"type":"TABLE","numRows":"\(rowCount)","schema":{"fields":[
                    {"name":"billing_account_id","type":"STRING"},
                    {"name":"cost","type":"FLOAT"},
                    {"name":"usage_start_time","type":"TIMESTAMP"},
                    {"name":"unused","type":"STRING"},
                    {"name":"credits","type":"RECORD","mode":"REPEATED","fields":[{"name":"name","type":"STRING"},{"name":"amount","type":"FLOAT"}]},
                    {"name":"currency","type":"STRING"}]}}
                    """
            case "/bigquery/v2/projects/fixture-project/datasets/billing/tables/" + table + "/data":
                #expect(testCase != "duplicate" && testCase != "oversized")
                #expect(query.first { $0.name == "selectedFields" }?.value == "billing_account_id,cost,usage_start_time,credits.amount,currency")
                #expect(query.first { $0.name == "formatOptions.useInt64Timestamp" }?.value == "true")
                if query.contains(where: { $0.name == "pageToken" && $0.value == "page-two" }) {
                    response = testCase == "missing-row" ? #"{"totalRows":"4"}"# : """
                        {"totalRows":"4","rows":[
                        {"f":[{"v":"000001-000002-000003"},{"v":"-1e-2"},{"v":"86400000001"},{"v":null},{"v":"USD"}]},
                        {"f":[{"v":"000001-000002-000003"},{"v":"990"},{"v":"172800000000"},{"v":[]},{"v":"INR"}]}]}
                        """
                } else {
                    let account = testCase == "wrong-account" ? "000004-000005-000006" : "000001-000002-000003"
                    response = """
                        {"totalRows":"4","pageToken":"page-two","rows":[
                        {"f":[{"v":"\(account)"},{"v":"1.1"},{"v":"86400000001"},{"v":[{"v":{"f":[{"v":"-0.15"}]}},{"v":{"f":[{"v":"-0.075"}]}}]},{"v":"INR"}]},
                        {"f":[{"v":"000001-000002-000003"},{"v":"0.200001"},{"v":"86400000002"},{"v":[]},{"v":"INR"}]}]}
                        """
                }
            default:
                Issue.record("Unexpected request: \(path)")
                throw LiveBillingError.invalidReport
            }
            return Data(response.utf8)
        }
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

    @Test func savesTimestampedBalanceAndPreservesExistingEntries() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("ledger.json")
        try Data(#"{"subscriptions":[],"charges":[]}"#.utf8).write(to: file)
        let store = BillingLedgerStore(file: file)
        let observed = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = APIBillingSnapshot(name: "Fixture API", currencyCode: "INR", promotionalCredits: 500,
            prepaidBalance: 0, spendingCap: nil, monthToDateSpending: Decimal(string: "0.03"),
            autoReload: .off, observedAt: observed, expiration: nil)
        let plan = TrackedSubscription(provider: nil, name: "Promotion", amount: 0, currencyCode: "USD",
                                       cadence: .monthly, renewal: nil, note: "Fixture promotion")
        _ = try await store.save(plan)
        _ = try await store.save(snapshot)
        _ = try await store.save(snapshot)
        let reopened = try await BillingLedgerStore(file: file).load()
        #expect(reopened.subscriptions.first?.note == "Fixture promotion")
        #expect(reopened.apiBillingSnapshots?.count == 1)
        #expect(reopened.apiBillingSnapshots?.first?.observedAt == observed)
        #expect(reopened.apiBillingSnapshots?.first?.prepaidBalance == 0)
        #expect(reopened.apiBillingSnapshots?.first?.spendingCap == nil)
        #expect(reopened.apiBillingSnapshots?.first?.autoReload == .off)
        let removed = try await store.removeAPIBillingSnapshot(snapshot.id)
        #expect(removed.apiBillingSnapshots?.isEmpty == true)
        #expect(removed.subscriptions.count == 1)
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
