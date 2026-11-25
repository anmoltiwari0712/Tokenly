import Foundation

actor ClaudeCodeImporter: HistoricalUsageAdapter {
    nonisolated let providerID = ProviderID.claudeCode

    static func defaultHome() -> URL {
        if let path = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
    }

    func run(home: URL, repository: any UsageImportRepository,
             progress: @Sendable (HistoricalImportReport) async -> Void = { _ in }) async throws -> HistoricalImportReport {
        var report = HistoricalImportReport()
        let projects = home.appendingPathComponent("projects", isDirectory: true).standardizedFileURL
        let files = try HistoricalJSONLImport.discover(in: projects, atDepth: 2, report: &report) { url in
            url.pathExtension == "jsonl" && UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil
        }
        return try await HistoricalJSONLImport.run(files: files, initialReport: report, provider: providerID,
                                                  format: "claude-transcript-v1", repository: repository, progress: progress) { file, source, resume, report in
            try Self.parse(file, source, resume, &report)
        }
    }

    private static func parse(_ file: HistoricalJSONLFile, _ source: ImportSource, _ resume: UInt64,
                              _ report: inout HistoricalImportReport) throws -> HistoricalJSONLImport.ParsedFile? {
        guard let session = UUID(uuidString: file.url.deletingPathExtension().lastPathComponent) else { return nil }
        let parser = ClaudeTranscriptParser(session: session, sourceID: source.sourceID)
        var records: [UsageRecord] = []
        var usageByMessage: [String: TokenCounts] = [:]
        var conflicts: Set<String> = []
        var unsupported = 0

        let end = try file.readLines(from: resume) { data, _ in
            switch data.map(parser.read) ?? .invalid {
            case .record(let record):
                if let previous = usageByMessage[record.requestID], previous != record.tokens {
                    conflicts.insert(record.requestID)
                }
                usageByMessage[record.requestID] = record.tokens
                records.append(record)
            case .unsupported:
                unsupported += 1
            case .invalid:
                report.invalidRecords += 1
            case .ignored:
                break
            }
            return true
        }
        if end < file.size || file.size == 0 { report.incompleteFiles += 1 }
        if unsupported > 0 && records.isEmpty && resume == 0 {
            report.unsupportedFiles += 1
            return nil
        }
        report.invalidRecords += unsupported
        if !conflicts.isEmpty {
            let before = records.count
            records.removeAll { conflicts.contains($0.requestID) }
            report.invalidRecords += before - records.count
        }
        return .init(end: end, records: records)
    }
}

private struct ClaudeTranscriptParser {
    enum Event {
        case ignored
        case unsupported
        case invalid
        case record(UsageRecord)
    }

    private struct Line: Decodable { let type: String }
    private struct Assistant: Decodable {
        let version: String?
        let timestamp: String
        let sessionId: UUID
        let cwd: String?
        let isSidechain: Bool?
        let message: Message
    }
    private struct Message: Decodable {
        let id: String
        let role: String
        let model: String
        let usage: Usage?
    }
    private struct Usage: Decodable {
        let inputTokens: Int64
        let outputTokens: Int64
        let cacheReadInputTokens: Int64?
        let cacheCreationInputTokens: Int64?

        var normalized: TokenCounts? {
            let counts: [Int64] = [inputTokens, cacheReadInputTokens ?? 0, cacheCreationInputTokens ?? 0, outputTokens]
            var total: Int64 = 0
            for count in counts {
                let (sum, overflow) = total.addingReportingOverflow(count)
                guard count >= 0, !overflow else { return nil }
                total = sum
            }
            return TokenCounts(freshInput: inputTokens, cachedInput: cacheReadInputTokens,
                               cacheCreation: cacheCreationInputTokens, output: outputTokens, reasoning: nil)
        }
    }

    let session: UUID
    let sourceID: String
    private let decoder: JSONDecoder

    init(session: UUID, sourceID: String) {
        self.session = session
        self.sourceID = sourceID
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
    }

    func read(_ data: Data) -> Event {
        guard let line = try? decoder.decode(Line.self, from: data) else { return .invalid }
        guard line.type == "assistant" else { return .ignored }
        guard let row = try? decoder.decode(Assistant.self, from: data) else { return .invalid }
        guard row.isSidechain != true else { return .ignored }
        guard Self.hasFinalUsage(row.version) else { return .unsupported }
        guard row.sessionId == session, row.message.role == "assistant", row.message.model.hasPrefix("claude-"),
              Self.isMessageID(row.message.id), let tokens = row.message.usage?.normalized,
              let timestamp = HistoricalJSONLImport.timestamp(row.timestamp) else { return .invalid }
        let reliability: UsageReliability = tokens.cachedInput == nil || tokens.cacheCreation == nil ? .incomplete : .verified
        return .record(UsageRecord(providerID: .claudeCode, modelID: row.message.model,
                                   projectID: HistoricalJSONLImport.workspace(row.cwd),
                                   sessionID: session.uuidString.lowercased(), requestID: row.message.id,
                                   timestamp: timestamp, tokens: tokens, estimatedCost: nil, actualCost: nil,
                                   sourceID: sourceID, reliability: reliability))
    }

    private static func hasFinalUsage(_ version: String?) -> Bool {
        guard let version else { return false }
        let components = version.split(separator: ".", omittingEmptySubsequences: false)
        return components.count == 3 && components[0] == "2" && components[1] == "1"
            && (Int(components[2]) ?? 0) >= 97
    }

    private static func isMessageID(_ value: String) -> Bool {
        value.hasPrefix("msg_") && value.utf8.count > 4 && value.utf8.count <= 256 && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45
        }
    }
}
