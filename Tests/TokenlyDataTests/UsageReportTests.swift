import Foundation
import Testing
@testable import TokenlyData

struct UsageReportTests {
    @Test func reportsAndExportsShareFilteredTotalsAndPreserveMissingValues() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try await SQLiteUsageRepository.open(file: directory.appendingPathComponent("usage.sqlite"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let start = try #require(calendar.date(from: DateComponents(year: 2025, month: 3, day: 9)))
        let range = try #require(UsageReportRange(from: start, through: start, calendar: calendar))
        #expect(range.selected.duration == 23 * 3_600)
        #expect(range.previous.duration == 24 * 3_600)
        let workspace = directory.appendingPathComponent("Old Project", isDirectory: true)
        let corrected = directory.appendingPathComponent("Corrected Project", isDirectory: true)
        let target = try await repository.createProject(at: corrected)
        let records = [
            request("previous", .codex, range.previous.start, input: 80),
            request("included", .codex, range.selected.start, project: workspace.path, input: 100, cache: 50),
            request("partial", .codex, range.selected.start.addingTimeInterval(60), input: nil),
            request("excluded", .codex, range.selected.end, input: 900),
            request("other", .geminiCLI, range.selected.start, input: 200)
        ]
        for provider in [.codex, .geminiCLI] as [ProviderID] {
            _ = try await repository.ingest(UsageImportBatch(source: ImportSource(providerID: provider, sourceID: "fixture"),
                expectedCheckpoint: nil, nextCheckpoint: ImportCheckpoint(sourceVersion: "fixture", position: 1),
                records: records.filter { $0.providerID == provider }))
        }
        try await repository.correctProject(for: ProjectSessionKey(provider: .codex, session: "fixture-session"),
                                            to: .project(target))

        let now = range.selected.end.addingTimeInterval(86_400)
        let report = try await repository.usageReport(range: range, provider: .codex, through: now, includeInsights: true)
        let direct = try await repository.totals(matching: UsageQuery(interval: range.selected, providerID: .codex))
        #expect(report.current.usage.totals == direct)
        #expect(report.current.usage.totals.knownTokens == 170)
        #expect(report.current.usage.incompleteRequests == 1)
        #expect(report.previous.usage.totals.knownTokens == 100)
        #expect(report.tokenChange == nil)
        #expect(report.recordedCacheShare == 1.0 / 3)
        #expect(report.insights.topProject?.name == "Corrected Project")
        #expect(report.insights.sessions.first?.estimated.amount == Decimal(string: "1.20"))

        let json = try report.jsonExport()
        let object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        let rows = try #require(object["rows"] as? [[String: Any]])
        #expect(object["currentStart"] as? String == "2025-03-09")
        #expect(object["currentEndExclusive"] as? String == "2025-03-10")
        #expect(rows.first?["knownTokens"] as? Int == 170)
        #expect((rows.first?["actualCosts"] as? [[String: Any]])?.isEmpty == true)
        #expect(rows.first?["reasoning"] as? [String: Int64] == ["value": 10, "recordedRequests": 2])
        #expect(!String(decoding: json, as: UTF8.self).contains(directory.path))

        let csv = String(decoding: report.csvExport(), as: UTF8.self)
        let lines = csv.split(separator: "\r\n")
        let headers = try #require(lines.first).split(separator: ",").map(String.init)
        let values = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        #expect(headers.count == values.count)
        let exported = Dictionary(uniqueKeysWithValues: zip(headers, values))
        #expect(exported["known_tokens"] == "170")
        #expect(exported["estimated_USD"] == "1.2")
        #expect(exported["actual_USD"] == "")
        #expect(exported["cache_creation"] == "")
        #expect(exported["start"] == "2025-03-09")
        #expect(exported["time_zone"] == calendar.timeZone.identifier)
        #expect(!csv.contains("fixture-session"))
    }

    @Test func workspaceDrillDownsReconcileAcrossAgentsWithSharedSessionIDs() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try await SQLiteUsageRepository.open(file: directory.appendingPathComponent("usage.sqlite"))
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let start = now.addingTimeInterval(-60)
        let project = try await store.createProject(at: directory.appendingPathComponent("Workspace"))
        for provider in [ProviderID.codex, .geminiCLI] {
            let rows = [request("old", provider, start.addingTimeInterval(-1), input: 999),
                        request("in", provider, start, input: 100, cache: 50),
                        request("partial", provider, now, input: nil),
                        request("future", provider, now.addingTimeInterval(1), input: 999)]
            _ = try await store.ingest(UsageImportBatch(source: ImportSource(providerID: provider, sourceID: "fixture"),
                expectedCheckpoint: nil, nextCheckpoint: ImportCheckpoint(sourceVersion: "1", position: 4), records: rows))
        }
        let key = ProjectSessionKey(provider: .codex, session: "fixture-session")
        try await store.correctProject(for: key, to: .project(project))
        let all = try await store.workspaceAnalytics(provider: nil, starting: start, through: now, hourly: true, calendar: .current)
        #expect(all.usage.totals.knownTokens == 340)
        #expect(all.usage.totals.requestCount == 4)
        #expect(all.buckets.values.compactMap(\.knownTokens).reduce(0, +) == 340)
        for provider in [ProviderID.codex, .geminiCLI] {
            let slices = all.history.values.compactMap { $0[provider] }
            #expect(slices.compactMap(\.knownTokens).reduce(0, +) == 170)
            #expect(slices.compactMap { $0.cachedInput.value }.reduce(0, +) == 50)
            #expect(slices.reduce(0) { $0 + $1.requestCount } == 2)
            #expect(slices.compactMap { $0.estimatedCosts["USD"]?.amount }.reduce(0, +) == Decimal(string: "1.20"))
            #expect(slices.reduce(0) { $0 + ($1.estimatedCosts["USD"]?.recordedRequests ?? 0) } == 2)
            #expect(slices.allSatisfy { $0.actualCosts.isEmpty })
        }
        #expect(all.sessions.count == 2)
        #expect(all.models.count == 2)
        #expect(all.sessionProjects[key] == [.project(project)])
        #expect(all.projects[.unassigned]?.totals.knownTokens == 170)
        let filtered = try await store.workspaceAnalytics(provider: .codex, starting: start, through: now, hourly: false, calendar: .current)
        let detail = try await store.projectReports(starting: start, through: now, calendar: .current, provider: .codex)
        #expect(filtered.usage.totals == detail.reports[.project(project)]?.usage.totals)
        #expect(filtered.usage.totals.knownInputTokens == 150)
        #expect(filtered.usage.totals.cacheCreation.value == nil)
        #expect(filtered.usage.incompleteRequests == 1)
        #expect(filtered.usage.totals.knownTokens == all.agents[.codex]?.totals.knownTokens)
    }

    @Test func workspaceLedgersReconcileWithCatalogPricingAndEmptyHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try await SQLiteUsageRepository.open(file: directory.appendingPathComponent("usage.sqlite"))
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let day = Calendar.current.startOfDay(for: now)
        let empty = try await repository.workspaceAnalytics(provider: nil, starting: day, through: now, hourly: false, calendar: .current)
        #expect(empty.sessions.isEmpty && empty.models.isEmpty && empty.projects.isEmpty)
        #expect(empty.usage.totals.workspaceCSVFields == ["", "", "", "0", "", "", "0"])

        let row = UsageRecord(providerID: .codex, modelID: "gpt-6.2-sol", projectID: nil, sessionID: "fixture",
                              requestID: "r1", timestamp: now,
                              tokens: TokenCounts(freshInput: 1_000_000, cachedInput: 2_000_000, cacheCreation: 1_000_000,
                                                  output: 1_000_000, reasoning: 500_000),
                              estimatedCost: nil, actualCost: nil, sourceID: "fixture", reliability: .verified)
        _ = try await repository.ingest(UsageImportBatch(source: ImportSource(providerID: .codex, sourceID: "fixture"),
            expectedCheckpoint: nil, nextCheckpoint: ImportCheckpoint(sourceVersion: "1", position: 1), records: [row]))
        let result = try await repository.workspaceAnalytics(provider: .codex, starting: day, through: now, hourly: false, calendar: .current)
        let expected = ["5000000", "4000000", "1000000", "1", "50.0", "14.7", "1"]
        #expect(result.usage.totals.workspaceCSVFields == expected)
        #expect(result.buckets[day]?.workspaceCSVFields == expected)
        #expect(result.models.values.first?.totals.workspaceCSVFields == expected)
        #expect(result.sessions.values.first?.usage.totals.workspaceCSVFields == expected)
        #expect(result.projects[.unassigned]?.totals.workspaceCSVFields == expected)
        #expect(result.projectProviders[.unassigned] == [.codex])
    }

    @Test func highlightsOnlyFreshQuotaWindows() {
        let now = Date(timeIntervalSince1970: 100_000)
        let active = QuotaWindow(id: .primary, remainingPercent: 15, durationMinutes: 300,
                                 resetsAt: now.addingTimeInterval(60))
        let reset = QuotaWindow(id: .secondary, remainingPercent: 0, durationMinutes: 300, resetsAt: now)
        let snapshot = QuotaSnapshot(providers: [
            ProviderQuota(id: .codex, updatedAt: now.addingTimeInterval(-60), windows: [active, reset]),
            ProviderQuota(id: .antigravity, updatedAt: now.addingTimeInterval(-1_000), windows: [active])
        ])
        let limits = UsageReportInsights.limits(in: snapshot, at: now)
        #expect(limits.map(\.provider) == [.codex])
        #expect(limits.map(\.window.id) == [.primary])
    }

    private func request(_ id: String, _ provider: ProviderID, _ date: Date, project: String? = nil,
                         input: Int64?, cache: Int64? = nil) -> UsageRecord {
        UsageRecord(providerID: provider, modelID: nil, projectID: project, sessionID: "fixture-session",
            requestID: id, timestamp: date, tokens: TokenCounts(freshInput: input, cachedInput: cache,
                cacheCreation: nil, output: input == nil ? nil : 20, reasoning: 5),
            estimatedCost: UsageCost(amount: Decimal(string: "0.60")!, currencyCode: "USD"),
            actualCost: nil, sourceID: "fixture", reliability: input == nil ? .incomplete : .verified)
    }
}
