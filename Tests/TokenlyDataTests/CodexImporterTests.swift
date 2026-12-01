import Foundation
@testable import TokenlyData

#if canImport(XCTest)
import XCTest
#else
import Testing
#endif

final class CodexImporterTests: UsageRepositoryTestCase {
    #if !canImport(XCTest)
    @Test
    #endif
    func testNewReaderReplaysPastAnOlderReadersCheckpoint() async throws {
        try await withCodexHome { home, path, store in
            let importer = CodexImporter()
            let prefix = [header(), context(), usage("resp_known")].joined(separator: "\n") + "\n"
            try Data(prefix.utf8).write(to: path)
            _ = try await importer.run(home: home, repository: store)

            // The earlier reader reached EOF but skipped a response it did not understand.
            try Data((prefix + usage("resp_recovered") + "\n").utf8).write(to: path)
            let source = ImportSource(providerID: .codex, sourceID: HistoricalJSONLFile.sourceID(for: path))
            let file = try HistoricalJSONLFile(url: path, format: "codex-rollout-v1")
            let old = ImportCheckpoint(sourceVersion: try file.fingerprint(at: file.size), position: Int64(file.size))
            let current = try await store.checkpoint(for: source)
            _ = try await store.ingest(UsageImportBatch(source: source, expectedCheckpoint: current, nextCheckpoint: old, records: []))

            let replay = try await importer.run(home: home, repository: store)
            expectEqual(replay.inserted, 1)
            expectEqual(replay.duplicates, 1)
            expectEqual(try await importer.run(home: home, repository: store).unchangedFiles, 1)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 220)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testSourceHealthSurvivesIdleScanMoveAndFormatRecovery() async throws {
        try await withCodexHome { home, path, store in
            let importer = CodexImporter()
            let original = [header(), context(), usage("resp_a"), usage("resp_b", total: 999)].joined(separator: "\n") + "\n"
            try Data(original.utf8).write(to: path)
            let partial = try await importer.run(home: home, repository: store)
            expectEqual(partial.filesWithSkippedRecords, 1)
            let idle = try await importer.run(home: home, repository: store)
            expectEqual(idle.healthLabel, partial.healthLabel)

            let moved = home.appendingPathComponent("moved.jsonl")
            try FileManager.default.moveItem(at: path, to: moved)
            let missing = try await importer.run(home: home, repository: store)
            expectEqual(missing.missingPreviousFiles, 1)
            expectEqual(missing.filesFound, 0)

            try Data((header(version: "0.170.0") + "\n").utf8).write(to: path)
            expectEqual(try await importer.run(home: home, repository: store).unsupportedFiles, 1)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 110)

            try Data(([header(), context(), usage("resp_a"), usage("resp_b")].joined(separator: "\n") + "\n").utf8)
                .write(to: path, options: .atomic)
            let recovered = try await importer.run(home: home, repository: store)
            expectEqual(recovered.duplicates, 1)
            expectEqual(recovered.inserted, 1)
            expectEqual(recovered.filesWithSkippedRecords, 0)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 220)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testFutureCliVersionsAndAliasedTokenKeysImportCleanly() async throws {
        try await withCodexHome { home, path, store in
            let aliasedUsage = #"{"type":"response_usage","timestamp":"2026-12-01T10:00:00Z","payload":{"id":"resp_future_1","thread_id":"\#(thread)","turn_id":"turn-one","usage":{"prompt_tokens":100,"cache_read_tokens":40,"cache_creation_input_tokens":20,"completion_tokens":10,"reasoning_tokens":5,"total":110}}}"#
            let rollout = [header(version: "0.180.0"), context(), usage("resp_future_0"), aliasedUsage].joined(separator: "\n") + "\n"
            try Data(rollout.utf8).write(to: path)

            let report = try await CodexImporter().run(home: home, repository: store)
            expectEqual(report.unsupportedFiles, 0)
            expectEqual(report.inserted, 2)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 220)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testUsesResponseIdentityAndDisjointTokenBuckets() async throws {
        try await withCodexHome { home, path, store in
            let contents = [header(), context(), legacy, usage("resp_one"), usage("resp_two"), usage("resp_one"),
                            usage("resp_invalid", total: 111), usage("turn-only-id"), usage("resp_foreign", thread: foreign),
                            usage("resp_without_context", turn: "unknown")].joined(separator: "\n") + "\n"
            try Data(contents.utf8).write(to: path)

            let importer: any HistoricalUsageAdapter = CodexImporter()
            let report = try await importer.run(home: home, repository: store, progress: { _ in })
            expectEqual(report.filesFound, 1)
            expectEqual(report.inserted, 3)
            expectEqual(report.duplicates, 1)
            expectEqual(report.invalidRecords, 3)
            expectEqual(try Data(contentsOf: path), Data(contents.utf8))

            let rows = try await store.records(matching: UsageQuery())
            guard let first = rows.first else { throw CocoaError(.fileReadCorruptFile) }
            expectEqual(first.tokens, TokenCounts(freshInput: 40, cachedInput: 40, cacheCreation: 20, output: 10, reasoning: 5))
            expectEqual(first.sessionID, thread)
            expectEqual(first.projectID, "/tmp/projects/example")
            expectEqual(first.modelID, "model-fixture")
            expectEqual(first.estimatedCost, nil)
            expectEqual(first.actualCost, nil)
            let unmatched = rows.first { $0.requestID == "resp_without_context" }
            expectEqual(unmatched?.projectID, "/tmp/default")
            expectEqual(unmatched?.modelID, nil)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 330)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testWaitsForCompleteLinesAndSkipsUnchangedFiles() async throws {
        try await withCodexHome { home, path, store in
            let prefix = [header(), context(), usage("resp_first")].joined(separator: "\n") + "\n"
            let next = usage("resp_next") + "\n"
            try Data((prefix + String(next.prefix(22))).utf8).write(to: path)
            let importer = CodexImporter()
            let source = ImportSource(providerID: .codex, sourceID: HistoricalJSONLFile.sourceID(for: path))

            let first = try await importer.run(home: home, repository: store)
            expectEqual(first.inserted, 1)
            expectEqual(first.incompleteFiles, 1)
            expectEqual(try await store.checkpoint(for: source)?.position, Int64(prefix.utf8.count))

            let handle = try FileHandle(forWritingTo: path)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(next.dropFirst(22).utf8))
            try handle.close()

            let second = try await importer.run(home: home, repository: store)
            expectEqual(second.inserted, 1)
            expectEqual(second.duplicates, 0)
            expectEqual(second.incompleteFiles, 0)
            let records = try await store.records(matching: UsageQuery(projectID: "/tmp/projects/example"))
            expectEqual(records.map(\.requestID), ["resp_first", "resp_next"])
            expectEqual(try await store.checkpoint(for: source)?.position, Int64((prefix + next).utf8.count))
            expectEqual(try await importer.run(home: home, repository: store).unchangedFiles, 1)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testDetectsReplacementAndDeduplicatesArchivedCopies() async throws {
        try await withCodexHome { home, path, store in
            let sample = [header(), context(), usage("resp_original")].joined(separator: "\n") + "\n"
            try Data(sample.utf8).write(to: path)
            let importer = CodexImporter()
            _ = try await importer.run(home: home, repository: store)

            let archive = home.appendingPathComponent("archived_sessions", isDirectory: true)
            try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: false)
            try FileManager.default.copyItem(at: path, to: archive.appendingPathComponent("rollout-archive.jsonl"))
            try Data((sample + usage("resp_replacement") + "\n").utf8).write(to: path, options: .atomic)

            let report = try await importer.run(home: home, repository: store)
            expectEqual(report.filesChecked, 2)
            expectEqual(report.inserted, 1)
            expectEqual(report.duplicates, 2)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 220)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testSkipsUnsupportedSourcesAndSymbolicLinks() async throws {
        try await withCodexHome { home, path, store in
            let folder = path.deletingLastPathComponent()
            try Data((header(version: "0.170.0") + "\n" + legacy + "\n").utf8).write(to: path)
            try Data((header(provider: "other") + "\n" + usage("resp_other") + "\n").utf8)
                .write(to: folder.appendingPathComponent("rollout-other.jsonl"))
            try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("rollout-link.jsonl"), withDestinationURL: path)

            let report = try await CodexImporter().run(home: home, repository: store)
            expectEqual(report.filesFound, 2)
            expectEqual(report.unsupportedFiles, 2)
            expectEqual(report.inserted, 0)
            expectEqual(try await store.records(matching: UsageQuery()), [])
        }
    }
}

private let thread = "a1a2a3a4-b1b2-4c3c-8d4d-eeeeeeeeeeee"
private let foreign = "a1a2a3a4-b1b2-4c3c-8d4d-ffffffffffff"
private let legacy = #"{"type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":9999999}}}}"#

private func header(version: String = "0.171.0-alpha.13.2", provider: String = "openai") -> String {
    #"{"type":"session_meta","payload":{"id":"\#(thread)","cli_version":"\#(version)","model_provider":"\#(provider)","cwd":"/tmp/default"}}"#
}

private func context() -> String {
    #"{"type":"turn_context","payload":{"turn_id":"turn-one","model":"model-fixture","cwd":"/tmp/projects/example/."}}"#
}

private func usage(_ id: String, total: Int = 110, thread: String = thread, turn: String = "turn-one") -> String {
    #"{"type":"token_usage_record","timestamp":"2026-11-25T22:45:01.123456Z","payload":{"response_id":"\#(id)","thread_id":"\#(thread)","turn_id":"\#(turn)","usage":{"input_tokens":100,"cached_input_tokens":40,"cache_write_input_tokens":20,"output_tokens":10,"reasoning_output_tokens":5,"total_tokens":\#(total)}}}"#
}

private func withCodexHome(_ operation: (URL, URL, SQLiteUsageRepository) async throws -> Void) async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let sessions = home.appendingPathComponent("sessions/2026/11/25", isDirectory: true)
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = try await SQLiteUsageRepository.open(file: home.appendingPathComponent("fixture.sqlite"))
    try await operation(home, sessions.appendingPathComponent("rollout-fixture.jsonl"), store)
}
