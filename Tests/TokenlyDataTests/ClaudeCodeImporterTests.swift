import Foundation
@testable import TokenlyData

#if canImport(XCTest)
import XCTest
#else
import Testing
#endif

final class ClaudeCodeImporterTests: UsageRepositoryTestCase {
    #if !canImport(XCTest)
    @Test
    #endif
    func testDeduplicatesBlocksWithoutSubtractingCacheCounts() async throws {
        try await withClaudeHome { home, transcript, store in
            let snapshot = """
            {"type":"user","message":{"cwd":"/other/location"}}
            \(assistant("msg_one", contentType: "thinking"))
            \(assistant("msg_one", contentType: "tool_use"))
            \(assistant("msg_two", cacheRead: "null", cacheCreation: "null"))
            """ + "\n"
            try Data(snapshot.utf8).write(to: transcript)
            let report = try await ClaudeCodeImporter().run(home: home, repository: store)
            expectEqual(report.inserted, 2)
            expectEqual(report.duplicates, 1)
            expectEqual(try Data(contentsOf: transcript), Data(snapshot.utf8))

            let records = try await store.records(matching: UsageQuery(providerID: .claudeCode))
            expectEqual(records.map(\.requestID), ["msg_one", "msg_two"])
            expectEqual(records.first?.tokens, TokenCounts(freshInput: 7, cachedInput: 1000, cacheCreation: 80,
                                                          output: 19, reasoning: nil))
            expectEqual(records.first?.projectID, "/tmp/projects/example")
            expectEqual(records.first?.modelID, "claude-sonnet-fixture")
            expectEqual(records.first?.sessionID, claudeSession)
            expectEqual(records.first?.reliability, .verified)
            expectEqual(records.last?.reliability, .incomplete)
            expectEqual(records.last?.tokens.cachedInput, nil)
            expectEqual(records.last?.actualCost, nil)
            expectEqual(try await store.totals(matching: UsageQuery(providerID: .claudeCode)).knownTokens, 1132)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testClaudeAndCodexImportIntoSeparateProviderTotals() async throws {
        try await withClaudeHome { home, transcript, store in
            try Data((assistant("msg_claude") + "\n").utf8).write(to: transcript)
            let sessions = home.appendingPathComponent("sessions", isDirectory: true)
            try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: false)
            let rollout = """
            {"type":"session_meta","payload":{"id":"\(claudeSession)","cli_version":"0.171.0-alpha.13.2","model_provider":"openai","cwd":"/tmp/projects/example"}}
            {"type":"token_usage_record","timestamp":"2026-11-25T23:00:00Z","payload":{"response_id":"resp_codex","thread_id":"\(claudeSession)","turn_id":"turn","usage":{"input_tokens":30,"cached_input_tokens":10,"cache_write_input_tokens":5,"output_tokens":20,"reasoning_output_tokens":3,"total_tokens":50}}}
            """ + "\n"
            try Data(rollout.utf8).write(to: sessions.appendingPathComponent("rollout-fixture.jsonl"))

            expectEqual(try await CodexImporter().run(home: home, repository: store).inserted, 1)
            expectEqual(try await ClaudeCodeImporter().run(home: home, repository: store).inserted, 1)
            let query = UsageQuery(providerID: .codex, projectID: "/tmp/projects/example")
            expectEqual(try await store.totals(matching: query).knownTokens, 50)
            expectEqual(try await store.totals(matching: UsageQuery(providerID: .claudeCode)).knownTokens, 1106)
            expectEqual(try await store.totals(matching: UsageQuery()).knownTokens, 1156)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testIncompleteTailResumesAndUnchangedFilesAreSkipped() async throws {
        try await withClaudeHome { home, transcript, store in
            let prefix = assistant("msg_first") + "\n"
            let next = assistant("msg_next") + "\n"
            try Data((prefix + String(next.prefix(20))).utf8).write(to: transcript)
            let importer = ClaudeCodeImporter()
            let source = ImportSource(providerID: .claudeCode, sourceID: HistoricalJSONLFile.sourceID(for: transcript))
            let first = try await importer.run(home: home, repository: store)
            expectEqual(first.inserted, 1)
            expectEqual(first.incompleteFiles, 1)
            expectEqual(try await store.checkpoint(for: source)?.position, Int64(prefix.utf8.count))

            let file = try FileHandle(forWritingTo: transcript)
            try file.seekToEnd()
            try file.write(contentsOf: Data(next.dropFirst(20).utf8))
            try file.close()
            expectEqual(try await importer.run(home: home, repository: store).inserted, 1)
            expectEqual(try await importer.run(home: home, repository: store).unchangedFiles, 1)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testSkipsOldSectionsConflictsAndFilesOutsideSessionScope() async throws {
        try await withClaudeHome { home, transcript, store in
            let old = transcript.deletingLastPathComponent().appendingPathComponent("11111111-2222-4333-8444-555555555555.jsonl")
            try Data((assistant("msg_old", version: "2.1.96", session: "11111111-2222-4333-8444-555555555555") + "\n").utf8)
                .write(to: old)
            let contents = [assistant("msg_valid"), assistant("msg_bad", input: -1),
                            assistant("msg_conflict"), assistant("msg_conflict", input: 9),
                            assistant("msg_sidechain", sidechain: true), assistant("msg_legacy", version: "2.0.50")]
                .joined(separator: "\n") + "\n"
            try Data(contents.utf8).write(to: transcript)
            let nested = transcript.deletingPathExtension().appendingPathComponent("subagents", isDirectory: true)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            try Data((assistant("msg_nested") + "\n").utf8).write(to: nested.appendingPathComponent(transcript.lastPathComponent))
            try FileManager.default.createSymbolicLink(at: transcript.deletingLastPathComponent()
                .appendingPathComponent("ffffffff-eeee-4ddd-8ccc-bbbbbbbbbbbb.jsonl"), withDestinationURL: transcript)

            let report = try await ClaudeCodeImporter().run(home: home, repository: store)
            expectEqual(report.filesFound, 2)
            expectEqual(report.unsupportedFiles, 1)
            expectEqual(report.invalidRecords, 4)
            expectEqual(try await store.records(matching: UsageQuery()).map(\.requestID), ["msg_valid"])
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testAcceptsFutureClaudeMajorAndMinorVersions() async throws {
        try await withClaudeHome { home, transcript, store in
            let contents = [
                assistant("msg_v22", version: "2.2.0"),
                assistant("msg_v30", version: "3.0.0")
            ].joined(separator: "\n") + "\n"
            try Data(contents.utf8).write(to: transcript)

            let report = try await ClaudeCodeImporter().run(home: home, repository: store)
            expectEqual(report.unsupportedFiles, 0)
            expectEqual(report.inserted, 2)
            expectEqual(try await store.records(matching: UsageQuery()).map(\.requestID), ["msg_v22", "msg_v30"])
        }
    }
}

private let claudeSession = "aaaabbbb-cccc-4ddd-8eee-ffffffffffff"

private func assistant(_ id: String, version: String = "2.1.143", session: String = claudeSession,
                       input: Int = 7, cacheRead: String = "1000", cacheCreation: String = "80",
                       sidechain: Bool = false, contentType: String = "text") -> String {
    #"{"type":"assistant","version":"\#(version)","timestamp":"2026-11-25T23:00:00.001Z","sessionId":"\#(session)","cwd":"/tmp/projects/example/.","isSidechain":\#(sidechain),"message":{"id":"\#(id)","role":"assistant","model":"claude-sonnet-fixture","content":[{"type":"\#(contentType)"}],"usage":{"input_tokens":\#(input),"cache_read_input_tokens":\#(cacheRead),"cache_creation_input_tokens":\#(cacheCreation),"output_tokens":19}}}"#
}

private func withClaudeHome(_ operation: (URL, URL, SQLiteUsageRepository) async throws -> Void) async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let projects = home.appendingPathComponent("projects/-tmp-projects-example", isDirectory: true)
    try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = try await SQLiteUsageRepository.open(file: home.appendingPathComponent("fixture.sqlite"))
    try await operation(home, projects.appendingPathComponent("\(claudeSession).jsonl"), store)
}
