import Foundation

struct CodexRolloutParser {
    enum Event {
        case metadata
        case ignored
        case legacySummary
        case invalid
        case usage(UsageRecord)
    }

    private struct Line: Decodable { let type: String; let timestamp: String? }
    private struct Row<Payload: Decodable>: Decodable { let payload: Payload }
    private struct Session: Decodable {
        let id: UUID
        let cliVersion: String
        let modelProvider: String
        let cwd: String?
    }
    private struct Turn: Decodable {
        let turnId: String
        let model: String?
        let cwd: String?
    }
    private struct Message: Decodable { let type: String }
    private struct Response: Decodable {
        let responseId: String
        let threadId: UUID
        let turnId: String
        let usage: Counts
    }
    private struct Counts: Decodable {
        let inputTokens: Int64
        let cachedInputTokens: Int64
        let cacheWriteInputTokens: Int64
        let outputTokens: Int64
        let reasoningOutputTokens: Int64
        let totalTokens: Int64

        func normalize() -> TokenCounts? {
            guard inputTokens >= 0, cachedInputTokens >= 0, cachedInputTokens <= inputTokens,
                  cacheWriteInputTokens >= 0, cacheWriteInputTokens <= inputTokens - cachedInputTokens,
                  outputTokens >= 0, reasoningOutputTokens >= 0, reasoningOutputTokens <= outputTokens else { return nil }
            let (total, overflow) = inputTokens.addingReportingOverflow(outputTokens)
            guard !overflow, total == totalTokens else { return nil }
            return TokenCounts(freshInput: inputTokens - cachedInputTokens - cacheWriteInputTokens,
                               cachedInput: cachedInputTokens, cacheCreation: cacheWriteInputTokens,
                               output: outputTokens, reasoning: reasoningOutputTokens)
        }
    }

    private let sourceID: String
    private let decoder: JSONDecoder
    private var session: Session?
    private var turns: [String: Turn] = [:]

    init(sourceID: String) {
        self.sourceID = sourceID
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
    }

    mutating func readHeader(_ data: Data) -> Bool {
        guard let line = try? decoder.decode(Line.self, from: data), line.type == "session_meta",
              let details = payload(Session.self, from: data), details.modelProvider == "openai",
              details.cliVersion == "0.171.0" || details.cliVersion.hasPrefix("0.171.0-") else { return false }
        session = details
        return true
    }

    mutating func read(_ data: Data, importUsage: Bool) -> Event {
        guard let session, let line = try? decoder.decode(Line.self, from: data) else {
            return importUsage ? .invalid : .ignored
        }
        switch line.type {
        case "turn_context":
            if let turn = payload(Turn.self, from: data) { turns[turn.turnId] = turn }
            return .metadata
        case "event_msg":
            return payload(Message.self, from: data)?.type == "token_count" ? .legacySummary : .ignored
        case "token_usage_record":
            guard importUsage else { return .ignored }
            guard let response = payload(Response.self, from: data), response.threadId == session.id,
                  Self.isResponseID(response.responseId), let tokens = response.usage.normalize(),
                  let timestamp = line.timestamp.flatMap(Self.timestamp) else { return .invalid }

            let turn = turns[response.turnId]
            let workspace = Self.workspace(turn?.cwd) ?? Self.workspace(session.cwd)
            return .usage(UsageRecord(providerID: .codex, modelID: turn?.model, projectID: workspace,
                                      sessionID: session.id.uuidString.lowercased(), requestID: response.responseId,
                                      timestamp: timestamp, tokens: tokens, estimatedCost: nil, actualCost: nil,
                                      sourceID: sourceID, reliability: .verified))
        default:
            return .ignored
        }
    }

    private func payload<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        try? decoder.decode(Row<T>.self, from: data).payload
    }

    private static func isResponseID(_ value: String) -> Bool {
        value.hasPrefix("resp_") && value.utf8.count > 5 && value.utf8.count <= 256 && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45
        }
    }

    private static func timestamp(_ value: String) -> Date? {
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }

    private static func workspace(_ path: String?) -> String? {
        guard let path, path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }
}
