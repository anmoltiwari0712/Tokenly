import Foundation

actor AntigravityImporter: HistoricalUsageAdapter {
    nonisolated let providerID = ProviderID.antigravity
    private static let folders = ["antigravity", "antigravity-ide", "antigravity-cli"]

    static func defaultHome() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini", isDirectory: true)
    }

    func run(home: URL, repository: any UsageImportRepository,
             progress: @Sendable (HistoricalImportReport) async -> Void = { _ in }) async throws -> HistoricalImportReport {
        var report = HistoricalImportReport()
        let files = try Self.folders.flatMap { folder in
            let root = home.appendingPathComponent(folder, isDirectory: true)
            return try Self.transcripts(in: root, report: &report)
        }
        var imported = try await HistoricalJSONLImport.run(files: files, initialReport: report, provider: providerID,
                                                  format: "antigravity-transcript-v2", repository: repository, progress: progress) { file, source, resume, report in
            try Self.parse(file, source: source, from: resume, report: &report)
        }
        let sessions = try AntigravityProjectHistory.read(home: home, folders: Self.folders)
        imported.projectMetadataChanged = try await repository.recordProjectSessions(sessions)
        return imported
    }

    private static func transcripts(in root: URL, report: inout HistoricalImportReport) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        func isDirectory(_ url: URL) throws -> Bool {
            let info = try url.resourceValues(forKeys: keys)
            return info.isDirectory == true && info.isSymbolicLink != true
        }
        let brain = root.appendingPathComponent("brain", isDirectory: true)
        let conversations: [URL]
        do {
            guard try isDirectory(root), try isDirectory(brain) else { return [] }
            conversations = try FileManager.default.contentsOfDirectory(at: brain, includingPropertiesForKeys: Array(keys),
                                                                        options: .skipsHiddenFiles)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        } catch {
            report.unreadableLocations += 1
            return []
        }

        return try conversations.compactMap { conversation in
            try Task.checkCancellation()
            guard UUID(uuidString: conversation.lastPathComponent) != nil else { return nil }
            let generated = conversation.appendingPathComponent(".system_generated", isDirectory: true)
            let logs = generated.appendingPathComponent("logs", isDirectory: true)
            let transcript = logs.appendingPathComponent("transcript.jsonl")
            do {
                guard try isDirectory(conversation), try isDirectory(generated), try isDirectory(logs) else { return nil }
                let info = try transcript.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                return info.isRegularFile == true && info.isSymbolicLink != true ? transcript : nil
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return nil
            } catch {
                report.unreadableLocations += 1
                return nil
            }
        }
    }

    private struct Event: Decodable {
        let type: String
        let source: String?
        let status: String?
    }

    private struct Response: Decodable {
        let stepIndex: UInt64
        let createdAt: String
        let inputTokens: Int64?
        let cacheReadTokens: Int64?
        let outputTokens: Int64?
        let model: String?

        var lacksUsage: Bool { inputTokens == nil && cacheReadTokens == nil && outputTokens == nil }

        var tokens: TokenCounts? {
            guard let inputTokens, inputTokens >= 0, let cacheReadTokens, cacheReadTokens >= 0,
                  let outputTokens, outputTokens >= 0 else { return nil }
            let (input, inputOverflow) = inputTokens.addingReportingOverflow(cacheReadTokens)
            guard !inputOverflow, !input.addingReportingOverflow(outputTokens).overflow else { return nil }
            return TokenCounts(freshInput: inputTokens, cachedInput: cacheReadTokens, cacheCreation: nil,
                               output: outputTokens, reasoning: nil)
        }
    }

    private static func parse(_ file: HistoricalJSONLFile, source: ImportSource, from resume: UInt64,
                              report: inout HistoricalImportReport) throws -> HistoricalJSONLImport.ParsedFile? {
        let session = file.url.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().lastPathComponent.lowercased()
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var records: [UsageRecord] = []
        var usageByRequest: [String: TokenCounts] = [:]
        var conflicts: Set<String> = []
        var missingUsage = 0

        let aliases = PricingCatalog.activeManifest.aliases
        let eventTypes = Set(aliases.antigravityEventTypes)

        let end = try file.readLines(from: resume) { data, _ in
            guard let data, let event = try? decoder.decode(Event.self, from: data) else {
                report.invalidRecords += 1
                return true
            }
            guard eventTypes.contains(event.type), event.source == "MODEL", event.status == "DONE" else { return true }
            if let response = try? decoder.decode(Response.self, from: data) {
                if response.lacksUsage {
                    missingUsage += 1
                    return true
                }
                guard let tokens = response.tokens,
                      let timeKey = canonicalTime(response.createdAt),
                      let timestamp = HistoricalJSONLImport.timestamp(response.createdAt) else {
                    report.invalidRecords += 1
                    return true
                }
                let request = "\(session):\(response.stepIndex):\(timeKey)"
                if let previous = usageByRequest[request], previous != tokens { conflicts.insert(request) }
                usageByRequest[request] = tokens
                records.append(UsageRecord(providerID: .antigravity, modelID: response.model.flatMap(validModel),
                                           projectID: nil, sessionID: session, requestID: request, timestamp: timestamp,
                                           tokens: tokens, estimatedCost: nil, actualCost: nil, sourceID: source.sourceID,
                                           reliability: .incomplete))
                return true
            }

            guard let dict = JSONAliasLookup.object(from: data),
                  let stepRaw = JSONAliasLookup.int64(in: dict, keys: ["step_index", "stepIndex"]),
                  stepRaw >= 0,
                  let createdAt = JSONAliasLookup.string(in: dict, keys: ["created_at", "createdAt", "timestamp"]),
                  let timeKey = canonicalTime(createdAt),
                  let timestamp = HistoricalJSONLImport.timestamp(createdAt) else {
                report.invalidRecords += 1
                return true
            }
            let inputTokens = JSONAliasLookup.int64(in: dict, keys: aliases.inputKeys)
            let cachedTokens = JSONAliasLookup.int64(in: dict, keys: aliases.cachedInputKeys)
            let outputTokens = JSONAliasLookup.int64(in: dict, keys: aliases.outputKeys)
            if inputTokens == nil && cachedTokens == nil && outputTokens == nil {
                missingUsage += 1
                return true
            }
            let fallbackResponse = Response(
                stepIndex: UInt64(stepRaw),
                createdAt: createdAt,
                inputTokens: inputTokens,
                cacheReadTokens: cachedTokens,
                outputTokens: outputTokens,
                model: JSONAliasLookup.string(in: dict, keys: ["model", "model_id", "modelId"])
            )
            guard let tokens = fallbackResponse.tokens else {
                report.invalidRecords += 1
                return true
            }
            let request = "\(session):\(fallbackResponse.stepIndex):\(timeKey)"
            if let previous = usageByRequest[request], previous != tokens { conflicts.insert(request) }
            usageByRequest[request] = tokens
            records.append(UsageRecord(providerID: .antigravity, modelID: fallbackResponse.model.flatMap(validModel),
                                       projectID: nil, sessionID: session, requestID: request, timestamp: timestamp,
                                       tokens: tokens, estimatedCost: nil, actualCost: nil, sourceID: source.sourceID,
                                       reliability: .incomplete))
            return true
        }

        if end < file.size || file.size == 0 { report.incompleteFiles += 1 }
        if missingUsage > 0 && records.isEmpty && resume == 0 {
            report.unsupportedFiles += 1
            return nil
        }
        report.invalidRecords += missingUsage
        let before = records.count
        records.removeAll { conflicts.contains($0.requestID) }
        report.invalidRecords += before - records.count
        return .init(end: end, records: records)
    }

    private static func canonicalTime(_ value: String) -> String? {
        guard value.range(of: #"\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,9})?Z\z"#,
                          options: .regularExpression) != nil else { return nil }
        var parts = value.dropLast().split(separator: ".", maxSplits: 1)
        if parts.count == 2 {
            while parts[1].last == "0" { parts[1].removeLast() }
            if parts[1].isEmpty { parts.removeLast() }
        }
        return parts.joined(separator: ".") + "Z"
    }

    private static func validModel(_ value: String) -> String? {
        value.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z"#, options: .regularExpression) == nil ? nil : value
    }
}
