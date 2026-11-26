import Foundation
import Testing
@testable import TokenlyData

struct ProviderQuotaTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func antigravityUsesGroupWindowsAndProviderResetTimes() throws {
        let reset = now.addingTimeInterval(3_600)
        let old = now.addingTimeInterval(-300)
        let data = Data("""
        {"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[
          {"name":"Gemini Models","buckets":[
            {"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.8175,"reset_time":"\(reset.ISO8601Format())"},
            {"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"\(old.ISO8601Format())"},
            {"id":"hidden","name":"Disabled","window":"weekly","remaining_fraction":0,"disabled":true},
            {"id":"credit","name":"Credits","window":"weekly","remaining_amount":5}
          ]},
          {"name":"Other Models","buckets":[
            {"id":"other-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.000001,"reset_time":"sliding"}
          ]}
        ]}}}
        """.utf8)
        let quota = try AntigravityQuotaClient.decode(data, at: now)
        #expect(quota.id == .antigravity)
        #expect(quota.windows.count == 3)
        #expect(quota.windows[0].title == "Gemini Models · Weekly window")
        #expect(abs(quota.windows[0].remainingPercent - 81.75) < 0.000001)
        #expect(quota.windows[0].resetsAt == reset)
        #expect(quota.windows[1].remainingPercent == 100)
        #expect(quota.windows[1].resetsAt == nil)
        #expect(quota.windows[2].status == .nearLimit)
        #expect(quota.windows[2].resetsAt == nil)
        #expect(AntigravityQuotaClient.supportsQuota("1.1.11\n"))
        #expect(!AntigravityQuotaClient.supportsQuota("1.1.10"))
        #expect(!AntigravityQuotaClient.supportsQuota("2.0.0"))
    }

    @Test
    func antigravityRejectsRegularTurnOutput() {
        let data = Data(#"{"status":"SUCCESS","num_turns":1,"command":{"name":"usage","data":{"groups":[]}}}"#.utf8)
        #expect(throws: (any Error).self) { try AntigravityQuotaClient.decode(data, at: now) }
    }

    @Test
    func eachProviderRetainsItsOwnObservationAndExpiry() throws {
        let window = QuotaWindow(id: .primary, remainingPercent: 42, durationMinutes: 300,
                                 resetsAt: now.addingTimeInterval(1_800))
        let claude = ProviderQuota(id: .claudeCode, updatedAt: now, windows: [window])
        let codex = ProviderQuota(id: .codex, updatedAt: now.addingTimeInterval(600), windows: [window])
        let latest = QuotaSnapshot(providers: [claude]).replacing(.codex, with: codex)
        let expiry = now.addingTimeInterval(900)
        let latestWindows = try #require(latest.quota(for: .claudeCode))
        #expect(latestWindows.updatedAt == now)
        #expect(latestWindows.status(for: window, at: expiry) == .stale)
        #expect(codex.status(for: window, at: expiry) == .healthy)
        #expect(latest.transitions(after: now) == [claude.staleAt, codex.staleAt])
        #expect(latest.transitions(after: now, for: [.claudeCode]) == [claude.staleAt])
        #expect(latest.replacing(.codex, with: nil).providers == [claude])
    }

    @Test func quotaCacheRejectsOversizedFilesAndSymbolicLinks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let quota = ProviderQuota(id: .claudeCode, updatedAt: now, windows: [
            QuotaWindow(id: .primary, remainingPercent: 30, durationMinutes: 300, resetsAt: now.addingTimeInterval(3600))
        ])
        let target = folder.appendingPathComponent("quota.json")
        let alias = folder.appendingPathComponent("alias.json")
        let encoded = try JSONEncoder().encode(quota)
        try encoded.write(to: target)
        #expect(ClaudeQuotaCapture.read(from: target) == quota)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        #expect(ClaudeQuotaCapture.read(from: alias) == nil)

        var padded = encoded
        padded.append(Data(repeating: 32, count: 16_384))
        try padded.write(to: target)
        #expect(ClaudeQuotaCapture.read(from: target) == nil)
    }

    @Test
    func claudeOnlyReadsAccountQuotaAndKeepsOriginalObservationOnRepaint() throws {
        let json = #"""
        {
          "rate_limits":{"five_hour":{"used_percentage":81.25,"resets_at":1800007200},
                         "seven_day":{"used_percentage":4,"resets_at":1800172800},
                         "spend_limit":{"used_percentage":97,"resets_at":1800007300}},
          "context_window":{"used_percentage":3},
          "workspace":{"current_dir":"/tmp/private-test"}
        }
        """#
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("sanitized.json")
        let input = directory.appendingPathComponent("input.json")

        func capture(_ value: String, at date: Date) throws -> ProviderQuota {
            try Data(value.utf8).write(to: input)
            let stream = try FileHandle(forReadingFrom: input)
            defer { try? stream.close() }
            return try ClaudeQuotaCapture.capture(from: stream, at: date, to: file)
        }

        let quota = try capture(json, at: now)
        #expect(quota.windows.map(\.remainingPercent) == [18.75, 96])
        #expect(quota.windows.map(\.resetsAt) == [now.addingTimeInterval(7_200), now.addingTimeInterval(172_800)])
        #expect(try capture(json, at: now.addingTimeInterval(60)).updatedAt == now)
        #expect(ClaudeQuotaCapture.read(from: file) == quota)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("private-test"))

        _ = try capture(#"{"context_window":{"used_percentage":11}}"#, at: now.addingTimeInterval(120))
        #expect(ClaudeQuotaCapture.read(from: file) == nil)
    }
}
