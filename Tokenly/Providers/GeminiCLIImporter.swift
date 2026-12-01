import CryptoKit
import Foundation

actor GeminiCLIImporter: HistoricalUsageAdapter {
    nonisolated let providerID = ProviderID.geminiCLI

    static func defaultHome() -> URL {
        if let path = ProcessInfo.processInfo.environment["GEMINI_CLI_HOME"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    func run(home: URL, repository: any UsageImportRepository,
             progress: @Sendable (HistoricalImportReport) async -> Void = { _ in }) async throws -> HistoricalImportReport {
        try await run(sessionRoots: [".gemini/tmp", ".cache/.gemini/tmp"].map {
            home.appendingPathComponent($0, isDirectory: true)
        }, repository: repository, progress: progress)
    }

    func runSelectedFolder(_ folder: URL, repository: any UsageImportRepository) async throws -> HistoricalImportReport {
        try await run(sessionRoots: [folder.appendingPathComponent("tmp", isDirectory: true)],
                      repository: repository, progress: { _ in })
    }

    private func run(sessionRoots: [URL], repository: any UsageImportRepository,
                     progress: @Sendable (HistoricalImportReport) async -> Void) async throws -> HistoricalImportReport {
        var report = HistoricalImportReport()
        let files = try sessionRoots.flatMap { directory in
            try HistoricalJSONLImport.discover(in: directory,
                                               atDepth: 3, report: &report) { url in
                url.deletingLastPathComponent().lastPathComponent == "chats"
                    && url.lastPathComponent.hasPrefix("session-")
                    && ["jsonl", "json"].contains(url.pathExtension)
            }
        }
        return try await HistoricalJSONLImport.run(files: files, initialReport: report, provider: providerID,
                                                  format: "gemini-cli-session-v2", repository: repository, progress: progress) { file, source, resume, report in
            try Self.parse(file, source: source, from: resume, report: &report)
        }
    }

    private struct Session: Decodable {
        let sessionId: String
        let projectHash: String
        let startTime: String
        let kind: String?

        func matches(_ file: URL) -> Bool {
            let prefix = sessionId.lowercased().prefix(8)
            return (kind == nil || kind == "main")
                && sessionId.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_-]{7,127}\z"#, options: .regularExpression) != nil
                && file.deletingPathExtension().lastPathComponent.lowercased().hasSuffix("-\(prefix)")
                && projectHash.range(of: #"\A[a-f0-9]{64}\z"#, options: .regularExpression) != nil
                && HistoricalJSONLImport.timestamp(startTime) != nil
        }
    }

    private struct Event: Decodable { let type: String? }

    private struct Message: Decodable {
        let id: UUID
        let timestamp: String
        let model: String?
        let tokens: Counts?
    }

    private struct Counts: Decodable {
        let input: Int64
        let output: Int64
        let cached: Int64
        let thoughts: Int64?
        let tool: Int64?
        let total: Int64

        var normalized: TokenCounts? {
            let reasoning = thoughts ?? 0
            let toolInput = tool ?? 0
            guard cached >= 0, cached <= input, output >= 0, reasoning >= 0, toolInput >= 0,
                  total > 0 else { return nil }
            let (prompt, promptOverflow) = input.addingReportingOverflow(toolInput)
            let (generated, outputOverflow) = output.addingReportingOverflow(reasoning)
            let (expectedTotal, totalOverflow) = prompt.addingReportingOverflow(generated)
            guard !promptOverflow, !outputOverflow, !totalOverflow, expectedTotal == total else { return nil }

            return TokenCounts(freshInput: prompt - cached, cachedInput: cached, cacheCreation: nil,
                               output: generated, reasoning: thoughts)
        }
    }

    private static func parse(_ file: HistoricalJSONLFile, source: ImportSource, from resume: UInt64,
                              report: inout HistoricalImportReport) throws -> HistoricalJSONLImport.ParsedFile? {
        guard file.url.pathExtension == "jsonl" else {
            report.unsupportedFiles += 1
            return nil
        }

        let decoder = JSONDecoder()
        var session: Session?
        var headerSeen = false
        let headerEnd = try file.readLines { data, _ in
            headerSeen = true
            session = data.flatMap { try? decoder.decode(Session.self, from: $0) }
            return false
        }
        guard let session, session.matches(file.url) else {
            if headerSeen {
                report.unsupportedFiles += 1
            } else {
                report.incompleteFiles += 1
            }
            return nil
        }

        let project = workspace(for: file.url, matching: session.projectHash)
        let sessionID = session.sessionId.lowercased()
        var records: [UsageRecord] = []
        var firstByID: [UUID: UsageRecord] = [:]
        var conflicts: Set<String> = []

        let aliases = PricingCatalog.activeManifest.aliases
        let messageTypes = Set(aliases.geminiMessageTypes)

        let end = try file.readLines(from: max(headerEnd, resume)) { data, _ in
            guard let data, let event = try? decoder.decode(Event.self, from: data) else {
                report.invalidRecords += 1
                return true
            }
            // History rewinds or tool patches affect the conversation, not previously recorded usage.
            guard event.type.map({ messageTypes.contains($0) }) == true else { return true }

            let resolvedMessage: Message
            if let decoded = try? decoder.decode(Message.self, from: data) {
                resolvedMessage = decoded
            } else if let dict = JSONAliasLookup.object(from: data),
                      let idRaw = JSONAliasLookup.string(in: dict, keys: ["id", "message_id", "messageId"]),
                      let msgId = UUID(uuidString: idRaw),
                      let timestampRaw = JSONAliasLookup.string(in: dict, keys: ["timestamp", "created_at"]) {
                let model = JSONAliasLookup.string(in: dict, keys: ["model", "model_id"])
                let tokensObj = dict["tokens"] as? [String: Any]
                let parsedCounts: Counts?
                if let tokensObj,
                   let inp = JSONAliasLookup.int64(in: tokensObj, keys: aliases.inputKeys),
                   let out = JSONAliasLookup.int64(in: tokensObj, keys: aliases.outputKeys),
                   let cch = JSONAliasLookup.int64(in: tokensObj, keys: aliases.cachedInputKeys),
                   let tot = JSONAliasLookup.int64(in: tokensObj, keys: aliases.totalKeys) {
                    parsedCounts = Counts(
                        input: inp,
                        output: out,
                        cached: cch,
                        thoughts: JSONAliasLookup.int64(in: tokensObj, keys: aliases.reasoningKeys),
                        tool: JSONAliasLookup.int64(in: tokensObj, keys: ["tool", "tool_tokens"]),
                        total: tot
                    )
                } else {
                    parsedCounts = nil
                }
                resolvedMessage = Message(id: msgId, timestamp: timestampRaw, model: model, tokens: parsedCounts)
            } else {
                report.invalidRecords += 1
                return true
            }

            // The writer can append metering later under the same UUID.
            guard let recorded = resolvedMessage.tokens else { return true }
            guard let tokens = recorded.normalized,
                  let timestamp = HistoricalJSONLImport.timestamp(resolvedMessage.timestamp) else {
                report.invalidRecords += 1
                return true
            }

            let model = resolvedMessage.model.flatMap { value in
                value.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._/-]{0,127}\z"#, options: .regularExpression) == nil ? nil : value
            }
            let record = UsageRecord(providerID: .geminiCLI, modelID: model, projectID: project, sessionID: sessionID,
                                     requestID: resolvedMessage.id.uuidString.lowercased(), timestamp: timestamp,
                                     tokens: tokens, estimatedCost: nil, actualCost: nil, sourceID: source.sourceID,
                                     reliability: tokens.reasoning == nil ? .incomplete : .verified)
            if let first = firstByID[resolvedMessage.id] {
                if first.tokens != tokens || first.timestamp != timestamp { conflicts.insert(record.requestID) }
            } else {
                firstByID[resolvedMessage.id] = record
            }
            records.append(record)
            return true
        }

        if end < file.size { report.incompleteFiles += 1 }
        let before = records.count
        records.removeAll { conflicts.contains($0.requestID) }
        report.invalidRecords += before - records.count
        return .init(end: end, records: records)
    }

    private static func workspace(for file: URL, matching hash: String) -> String? {
        let marker = file.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".project_root")
        guard let input = try? HistoricalJSONLFile(url: marker, format: "gemini-cli-project-root"),
              let bytes = try? input.readBytes(limit: 16_384),
              let path = String(data: bytes, encoding: .utf8),
              let workspace = HistoricalJSONLImport.workspace(path) else { return nil }
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return digest == hash ? workspace : nil
    }
}
