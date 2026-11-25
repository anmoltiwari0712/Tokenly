import Foundation
@testable import TokenlyData

#if canImport(XCTest)
import XCTest
#else
import Testing
#endif

final class AntigravityImporterTests: UsageRepositoryTestCase {
    #if !canImport(XCTest)
    @Test
    #endif
    func testImportsOnlyCompletedMeteredResponsesAndPreservesUnknowns() async throws {
        try await withHome { home, store in
            let file = try transcript(in: home)
            let rows = [
                response(step: 1),
                response(step: 2, status: "ERROR"),
                response(step: 3, type: "CHECKPOINT"),
                response(step: 4, counts: #""input_tokens":-1,"cache_read_tokens":200,"output_tokens":8"#),
                response(step: 5, counts: #""input_tokens":9223372036854775807,"cache_read_tokens":200,"output_tokens":8"#),
                response(step: 6, counts: #""input_tokens":4,"output_tokens":8"#),
                response(step: 7, counts: ""),
                response(step: 8, source: "SYSTEM")
            ]
            let data = Data((rows.joined(separator: "\n") + "\n").utf8)
            try data.write(to: file)
            // This is a parallel export of the same conversation.
            try data.write(to: file.deletingLastPathComponent().appendingPathComponent("transcript_full.jsonl"))
            let countFree = try transcript(in: home, folder: "antigravity-ide")
            try Data((response(step: 1, counts: "") + "\n").utf8).write(to: countFree)

            let report = try await AntigravityImporter().run(home: home, repository: store)
            expectEqual(report.filesFound, 2)
            expectEqual(report.unsupportedFiles, 1)
            expectEqual(report.inserted, 1)
            expectEqual(report.invalidRecords, 4)

            let records = try await store.records(matching: UsageQuery(providerID: .antigravity))
            expectEqual(records.count, 1)
            expectEqual(records.first?.tokens, TokenCounts(freshInput: 7, cachedInput: 200, cacheCreation: nil,
                                                          output: 8, reasoning: nil))
            expectEqual(records.first?.sessionID, session)
            expectEqual(records.first?.modelID, "gemini-fixture")
            expectEqual(records.first?.projectID, nil)
            expectEqual(records.first?.reliability, .incomplete)
            expectEqual(try await store.totals(matching: UsageQuery(providerID: .antigravity)).knownTokens, 215)
            expectEqual(try Data(contentsOf: file), data)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testDeduplicatesCopiesAndImportsReusedStepWithNewTimestamp() async throws {
        try await withHome { home, store in
            let file = try transcript(in: home)
            let copy = try transcript(in: home, folder: "antigravity-ide")
            let original = response(step: 1) + "\n"
            try Data(original.utf8).write(to: file)
            try Data((response(step: 1, time: "2026-11-25T20:01:00.000Z") + "\n").utf8).write(to: copy)
            let importer = AntigravityImporter()
            let first = try await importer.run(home: home, repository: store)
            expectEqual(first.inserted, 1)
            expectEqual(first.duplicates, 1)

            let replacement = response(step: 1, time: "2026-11-25T20:01:02Z") + "\n"
            try Data((original + replacement.dropLast()).utf8).write(to: file)
            let incomplete = try await importer.run(home: home, repository: store)
            expectEqual(incomplete.incompleteFiles, 1)
            expectEqual(incomplete.inserted, 0)
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data([10]))
            try handle.close()

            let second = try await importer.run(home: home, repository: store)
            expectEqual(second.inserted, 1)
            expectEqual(second.duplicates, 0)
            expectEqual(try await importer.run(home: home, repository: store).unchangedFiles, 2)
            expectEqual(try await store.totals(matching: UsageQuery(providerID: .antigravity)).knownTokens, 430)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testRejectsConflictingIdentityAndSymbolicLink() async throws {
        try await withHome { home, store in
            let file = try transcript(in: home)
            let conflicting = response(step: 2, counts: #""input_tokens":3,"cache_read_tokens":1,"output_tokens":8"#)
            try Data(([response(step: 1), response(step: 2), conflicting].joined(separator: "\n") + "\n").utf8).write(to: file)
            let link = try transcript(in: home, folder: "antigravity-ide")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

            let report = try await AntigravityImporter().run(home: home, repository: store)
            expectEqual(report.filesFound, 1)
            expectEqual(report.invalidRecords, 2)
            expectEqual(report.inserted, 1)
        }
    }
}

private let session = "b1a2a3a4-b1b2-4c3c-8d4d-eeeeeeeeeeee"

private func transcript(in home: URL, folder: String = "antigravity") throws -> URL {
    let directory = home.appendingPathComponent("\(folder)/brain/\(session)/.system_generated/logs")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appendingPathComponent("transcript.jsonl")
}

private func response(step: UInt64, time: String = "2026-11-25T20:01:00Z", status: String = "DONE",
                      type: String = "PLANNER_RESPONSE", source: String = "MODEL",
                      counts: String = #""input_tokens":7,"cache_read_tokens":200,"output_tokens":8"#) -> String {
    let metering = counts.isEmpty ? "" : ",\(counts)"
    return #"{"type":"\#(type)","status":"\#(status)","source":"\#(source)","step_index":\#(step),"created_at":"\#(time)","model":"gemini-fixture"\#(metering)}"#
}

private func withHome(_ operation: (URL, SQLiteUsageRepository) async throws -> Void) async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = try await SQLiteUsageRepository.open(file: home.appendingPathComponent("fixture.sqlite"))
    try await operation(home, store)
}
