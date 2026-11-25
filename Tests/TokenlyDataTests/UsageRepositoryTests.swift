import Foundation
@testable import TokenlyData

#if canImport(XCTest)
import XCTest
typealias UsageRepositoryTestCase = XCTestCase
#else
import Testing
class UsageRepositoryTestCase {}
#endif

final class UsageRepositoryTests: UsageRepositoryTestCase {
    #if !canImport(XCTest)
    @Test
    #endif
    func testReopeningPreservesUsageAndSupportsHalfOpenFilters() async throws {
        try await withDatabase { file in
            let first = record("request-1", seconds: 0.25)
            let last = record("request-2", seconds: 60, project: "Other Workspace")
            do {
                let repository = try await SQLiteUsageRepository.open(file: file)
                let imported = try await repository.ingest(batch([last, first]))
                expectEqual(imported, UsageImportResult(inserted: 2, duplicates: 0))
            }

            let reopened = try await SQLiteUsageRepository.open(file: file)
            let reader: any UsageRepository = reopened
            let writer: any UsageImportRepository = reopened
            expectEqual(try await reader.records(matching: UsageQuery()), [first, last])
            expectEqual(try await writer.checkpoint(for: source), checkpoint(120))

            let interval = DateInterval(start: first.timestamp, end: last.timestamp)
            let query = UsageQuery(interval: interval, providerID: .codex, projectID: first.projectID, modelID: first.modelID)
            expectEqual(try await reader.records(matching: query), [first])
            expectEqual(try await reader.records(matching: UsageQuery(projectID: "Other Workspace")), [last])
            expectEqual(try await reader.records(matching: UsageQuery(modelID: "Someone’s 'model'")), [])
            expectEqual(try await reader.records(matching: UsageQuery(providerID: .claudeCode)), [])
            expectEqual(try await reopened.recordCount(for: .codex, through: first.timestamp.addingTimeInterval(-0.01)), 0)
            expectEqual(try await reopened.recordCount(for: .codex, through: first.timestamp), 1)
            expectEqual(try await reopened.recordCount(for: .codex, through: last.timestamp), 2)
            expectEqual(try await reopened.recordCount(for: .claudeCode, through: last.timestamp), 0)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testRetriesAndOtherSourcesDeduplicateByProviderRequest() async throws {
        try await withDatabase { file in
            let repository = try await SQLiteUsageRepository.open(file: file)
            let first = record("shared-id")
            let original = batch([first, first])
            expectEqual(try await repository.ingest(original), UsageImportResult(inserted: 1, duplicates: 1))
            expectEqual(try await repository.ingest(original), UsageImportResult(inserted: 0, duplicates: 2))

            let otherFile = ImportSource(providerID: .codex, sourceID: "fixture-two")
            let repeated = record("shared-id", source: otherFile, project: "Repeated metadata")
            expectEqual(try await repository.ingest(batch([repeated], source: otherFile)),
                        UsageImportResult(inserted: 0, duplicates: 1))

            let otherProvider = ImportSource(providerID: .claudeCode, sourceID: source.sourceID)
            let independent = record("shared-id", source: otherProvider, seconds: 1)
            expectEqual(try await repository.ingest(batch([independent], source: otherProvider)),
                        UsageImportResult(inserted: 1, duplicates: 0))

            let rotated = checkpoint(4, version: "fixture-v2")
            expectEqual(try await repository.ingest(batch([first], expected: checkpoint(120), next: rotated)),
                        UsageImportResult(inserted: 0, duplicates: 1))
            let skipped = checkpoint(9, version: "fixture-v2")
            expectEqual(try await repository.ingest(batch([], expected: rotated, next: skipped)),
                        UsageImportResult(inserted: 0, duplicates: 0))
            expectEqual(try await repository.checkpoint(for: source), skipped)
            expectEqual(try await repository.checkpoint(for: otherFile), checkpoint(120))
            expectEqual(try await repository.records(matching: UsageQuery()), [first, independent])
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testInvalidBatchRollsBackRecordsAndCheckpoint() async throws {
        try await withDatabase { file in
            let repository = try await SQLiteUsageRepository.open(file: file)
            let current = checkpoint(20)
            let first = record("already-imported")
            _ = try await repository.ingest(batch([first], next: current))

            let new = record("new-request", seconds: 1)
            let invalid = record("invalid-reasoning", tokens: TokenCounts(freshInput: 10, cachedInput: nil,
                                                                         cacheCreation: nil, output: 4, reasoning: 5))
            expectEqual(try await storeError {
                _ = try await repository.ingest(batch([new, invalid], expected: current))
            }, .invalidRecord)
            expectEqual(try await repository.records(matching: UsageQuery()), [first])
            expectEqual(try await repository.checkpoint(for: source), current)

            expectEqual(try await storeError {
                _ = try await repository.ingest(batch([new], expected: current, next: checkpoint(19)))
            }, .invalidCheckpoint)
            expectEqual(try await storeError {
                _ = try await repository.ingest(batch([new], next: current))
            }, .checkpointConflict(current: current))
            expectEqual(try await repository.records(matching: UsageQuery()), [first])
            expectEqual(try await repository.ingest(batch([new], expected: current)),
                        UsageImportResult(inserted: 1, duplicates: 0))
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testConcurrentConnectionsCannotOverwriteCheckpoint() async throws {
        try await withDatabase { file in
            let first = try await SQLiteUsageRepository.open(file: file)
            let second = try await SQLiteUsageRepository.open(file: file)
            let batchA = batch([record("a")], next: checkpoint(10))
            let batchB = batch([record("b")], next: checkpoint(20))

            async let errorA = storeError { _ = try await first.ingest(batchA) }
            async let errorB = storeError { _ = try await second.ingest(batchB) }
            let (resultA, resultB) = try await (errorA, errorB)

            let winner = resultA == nil ? batchA : batchB
            expectEqual([resultA, resultB].compactMap { $0 }, [.checkpointConflict(current: winner.nextCheckpoint)])
            expectEqual(try await second.checkpoint(for: source), winner.nextCheckpoint)
            expectEqual(try await first.records(matching: UsageQuery()), winner.records)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testAccountingPreservesUnknownsAndSeparatesCostsByTypeAndCurrency() async throws {
        try await withDatabase { file in
            let repository = try await SQLiteUsageRepository.open(file: file)
            let first = record("detailed", estimated: cost("0.1234567890123456789"), actual: cost("0.005"))
            let second = record("partial", seconds: 1, tokens: TokenCounts(freshInput: nil, cachedInput: 0,
                                cacheCreation: nil, output: 50, reasoning: nil), estimated: cost("0.0000000000000000001"),
                                actual: cost("1.2", currency: "EUR"))
            let third = record("unavailable", seconds: 2, project: "Unknown",
                               tokens: TokenCounts(freshInput: nil, cachedInput: nil, cacheCreation: nil, output: nil, reasoning: 7))
            _ = try await repository.ingest(batch([first, second, third]))

            let totals = try await repository.totals(matching: UsageQuery())
            expectEqual(totals.requestCount, 3)
            expectEqual(totals.freshInput.value, 100)
            expectEqual(totals.freshInput.recordedRequests, 1)
            expectEqual(totals.cachedInput.value, 40)
            expectEqual(totals.cachedInput.recordedRequests, 2)
            expectEqual(totals.cacheCreation.value, 10)
            expectEqual(totals.output.value, 80)
            expectEqual(totals.reasoning.value, 19)
            expectEqual(totals.knownTokens, 230)
            expectEqual(totals.estimatedCosts["USD"]?.amount, cost("0.123456789012345679").amount)
            expectEqual(totals.estimatedCosts["USD"]?.recordedRequests, 2)
            expectEqual(totals.actualCosts["USD"]?.amount, cost("0.005").amount)
            expectEqual(totals.actualCosts["EUR"]?.amount, cost("1.2").amount)
            expectEqual(totals.estimatedCosts["EUR"], nil)

            let unknown = try await repository.totals(matching: UsageQuery(projectID: "Unknown"))
            expectEqual(unknown.requestCount, 1)
            expectEqual(unknown.output.value, nil)
            expectEqual(unknown.reasoning.value, 7)
            expectEqual(unknown.knownTokens, nil)
            expectEqual(unknown.actualCosts, [:])
            let partial = try await repository.totals(matching: UsageQuery(interval: DateInterval(start: second.timestamp, end: third.timestamp)))
            expectEqual(partial.cachedInput.value, 0)
            expectEqual(partial.cachedInput.recordedRequests, 1)
            expectEqual(try await repository.totals(matching: UsageQuery(projectID: "Missing")), UsageTotals())
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testOverflowIsReportedInsteadOfReturningRoundedTotals() async throws {
        try await withDatabase { file in
            let repository = try await SQLiteUsageRepository.open(file: file)
            let oversized = record("overflow", tokens: TokenCounts(freshInput: .max, cachedInput: nil,
                                                                   cacheCreation: nil, output: 1, reasoning: nil))
            _ = try await repository.ingest(batch([oversized]))
            expectEqual(try await storeError {
                _ = try await repository.totals(matching: UsageQuery())
            }, .numericOverflow)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testMigrationsRollbackAndRejectNewerDatabases() async throws {
        try await withDatabase { file in
            do {
                let database = try SQLiteDatabase(file: file)
                try database.execute("CREATE TABLE import_checkpoints (fixture TEXT)")
            }
            let error = try await storeError { _ = try await SQLiteUsageRepository.open(file: file) }
            let migrationFailed: Bool
            if case .sqlite = error { migrationFailed = true } else { migrationFailed = false }
            expectEqual(migrationFailed, true)
            if migrationFailed {
                let database = try SQLiteDatabase(file: file)
                let schema = try database.prepare("SELECT name FROM sqlite_master WHERE name = 'usage_records'")
                expectEqual(try schema.step(), false)
                let version = try database.prepare("PRAGMA user_version")
                expectEqual(try version.step(), true)
                expectEqual(version.integer(0), 0)
                try database.execute("PRAGMA user_version = 99")
            }
            expectEqual(try await storeError { _ = try await SQLiteUsageRepository.open(file: file) }, .unsupportedSchema(99))
        }
    }
}

private let source = ImportSource(providerID: .codex, sourceID: "fixture-one")

private func checkpoint(_ position: Int64, version: String = "fixture-v1") -> ImportCheckpoint {
    ImportCheckpoint(sourceVersion: version, position: position)
}

private func batch(_ records: [UsageRecord], source: ImportSource = source, expected: ImportCheckpoint? = nil,
                   next: ImportCheckpoint = checkpoint(120)) -> UsageImportBatch {
    UsageImportBatch(source: source, expectedCheckpoint: expected, nextCheckpoint: next, records: records)
}

private func record(_ id: String, source: ImportSource = source, seconds: TimeInterval = 0, project: String = "Workspace",
                    tokens: TokenCounts = TokenCounts(freshInput: 100, cachedInput: 40, cacheCreation: 10, output: 30, reasoning: 12),
                    estimated: UsageCost? = nil, actual: UsageCost? = nil) -> UsageRecord {
    UsageRecord(providerID: source.providerID, modelID: "fixture-model", projectID: project, sessionID: "fixture-session",
                requestID: id, timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + seconds), tokens: tokens,
                estimatedCost: estimated, actualCost: actual, sourceID: source.sourceID, reliability: .verified)
}

private func cost(_ amount: String, currency: String = "USD") -> UsageCost {
    UsageCost(amount: Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))!, currencyCode: currency)
}

private func withDatabase(_ operation: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await operation(directory.appendingPathComponent("usage.sqlite"))
}

private func storeError(_ operation: () async throws -> Void) async throws -> UsageStoreError? {
    do {
        try await operation()
        return nil
    } catch let error as UsageStoreError {
        return error
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, file: StaticString = #filePath, line: UInt = #line) {
    #if canImport(XCTest)
    XCTAssertEqual(actual, expected, file: file, line: line)
    #else
    #expect(actual == expected, "\(file):\(line)")
    #endif
}
