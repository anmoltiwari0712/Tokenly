import CryptoKit
import Foundation
@testable import TokenlyData

#if canImport(XCTest)
import XCTest
#else
import Testing
#endif

final class GeminiCLIImporterTests: UsageRepositoryTestCase {
    #if !canImport(XCTest)
    @Test
    #endif
    func testNormalizesToolPromptsCacheAndThinkingAndVerifiesWorkspace() async throws {
        try await withGeminiHome { home, store in
            let session = "a1a2a3a4-b1b2-4c3c-8d4d-eeeeeeeeeeee"
            let file = try geminiSession(home, session: session, folder: "test-folder")
            let directory = file.deletingLastPathComponent().deletingLastPathComponent()
            let marker = directory.appendingPathComponent(".project_root")
            let workspace = "/tmp/Workspace Name"
            try Data(workspace.utf8).write(to: marker)
            let input = [
                header(session, workspace: workspace),
                message(1),
                message(1),
                message(2, counts: #"{"input":100,"cached":101,"output":10,"thoughts":7,"tool":4,"total":121}"#),
                message(3, counts: #"{"input":100,"cached":50,"output":10,"thoughts":7,"tool":4,"total":70}"#),
                message(4, counts: #"{"input":9223372036854775807,"cached":10,"output":0,"tool":1,"total":9223372036854775807}"#)
            ].joined(separator: "\n") + "\n"
            try Data(input.utf8).write(to: file)

            let report = try await GeminiCLIImporter().run(home: home, repository: store)
            expectEqual(report.inserted, 1)
            expectEqual(report.duplicates, 1)
            expectEqual(report.invalidRecords, 3)

            let query = UsageQuery(providerID: .geminiCLI, projectID: workspace)
            let rows = try await store.records(matching: query)
            expectEqual(rows.count, 1)
            expectEqual(rows.first?.tokens, TokenCounts(freshInput: 54, cachedInput: 50, cacheCreation: nil,
                                                       output: 17, reasoning: 7))
            expectEqual(rows.first?.modelID, "gemini-fixture")
            expectEqual(rows.first?.sessionID, session)
            expectEqual(rows.first?.actualCost, nil)
            expectEqual(try await store.totals(matching: query).knownTokens, 121)
            expectEqual(try Data(contentsOf: file), Data(input.utf8))
            expectEqual(try Data(contentsOf: marker), Data(workspace.utf8))
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testLaterMeteringAndRewindsKeepOneResponseAcrossRepeatedImports() async throws {
        try await withGeminiHome { home, store in
            let session = "test-session-42"
            let file = try geminiSession(home, session: session, folder: "test-folder")
            let original = header(session, workspace: "/tmp/Workspace") + "\n" + message(1, counts: "null") + "\n"
            let row = message(1)
            try Data((original + row).utf8).write(to: file)
            let importer = GeminiCLIImporter()
            let first = try await importer.run(home: home, repository: store)
            expectEqual(first.incompleteFiles, 1)
            expectEqual(first.inserted, 0)

            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(("\n" + #"{"$rewindTo":"00000000-0000-4000-8000-000000000001"}"# + "\n").utf8))
            try handle.close()
            expectEqual(try await importer.run(home: home, repository: store).inserted, 1)

            let mirrored = try geminiSession(home, session: session, folder: "mirror", sandboxed: true)
            try Data((original + row + "\n").utf8).write(to: mirrored)
            let repeatRun = try await importer.run(home: home, repository: store)
            expectEqual(repeatRun.inserted, 0)
            expectEqual(repeatRun.duplicates, 1)
            expectEqual(repeatRun.unchangedFiles, 1)
            expectEqual(try await store.totals(matching: UsageQuery(providerID: .geminiCLI)).knownTokens, 121)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testLeavesUnmatchedWorkspaceUnknownAndRejectsWrongSessionHeader() async throws {
        try await withGeminiHome { home, store in
            let session = "a1a2a3a4-b1b2-4c3c-8d4d-eeeeeeeeeeee"
            let file = try geminiSession(home, session: session, folder: "test-folder")
            let marker = file.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".project_root")
            try Data("/tmp/Unrelated".utf8).write(to: marker)
            let minimal = message(1, counts: #"{"input":15,"cached":3,"output":2,"total":17}"#)
            let text = header(session, workspace: "/tmp/Workspace") + "\n" + minimal + "\n"
            try Data(text.utf8).write(to: file)
            let wrong = try geminiSession(home, session: "d1a2a3a4-b1b2-4c3c-8d4d-eeeeeeeeeeee", folder: "test-folder")
            try Data(text.utf8).write(to: wrong)
            let legacy = wrong.deletingPathExtension().appendingPathExtension("json")
            try Data("{}".utf8).write(to: legacy)

            let report = try await GeminiCLIImporter().run(home: home, repository: store)
            expectEqual(report.unsupportedFiles, 2)
            expectEqual(report.inserted, 1)
            let rows = try await store.records(matching: UsageQuery(providerID: .geminiCLI))
            expectEqual(rows.first?.projectID, nil)
            expectEqual(rows.first?.tokens.reasoning, nil)
            expectEqual(rows.first?.reliability, .incomplete)
        }
    }
}

private func geminiSession(_ home: URL, session: String, folder: String, sandboxed: Bool = false) throws -> URL {
    let root = sandboxed ? ".cache/.gemini" : ".gemini"
    let chats = home.appendingPathComponent("\(root)/tmp/\(folder)/chats")
    try FileManager.default.createDirectory(at: chats, withIntermediateDirectories: true)
    return chats.appendingPathComponent("session-2026-11-25T20-00-\(session.prefix(8)).jsonl")
}

private func header(_ session: String, workspace: String) -> String {
    let hash = SHA256.hash(data: Data(workspace.utf8)).map { String(format: "%02x", $0) }.joined()
    return #"{"sessionId":"\#(session)","projectHash":"\#(hash)","startTime":"2026-11-25T20:00:00Z","kind":"main"}"#
}

private func message(_ index: Int, counts: String = #"{"input":100,"cached":50,"output":10,"thoughts":7,"tool":4,"total":121}"#) -> String {
    let suffix = String(format: "%012d", index)
    return #"{"id":"00000000-0000-4000-8000-\#(suffix)","timestamp":"2026-11-25T20:01:00.125Z","type":"gemini","model":"gemini-fixture","tokens":\#(counts)}"#
}

private func withGeminiHome(_ operation: (URL, SQLiteUsageRepository) async throws -> Void) async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = try await SQLiteUsageRepository.open(file: home.appendingPathComponent("fixture.sqlite"))
    try await operation(home, store)
}
