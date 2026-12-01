import Foundation

actor CodexImporter: HistoricalUsageAdapter {
    nonisolated let providerID = ProviderID.codex

    static func defaultHome() -> URL {
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    func run(home: URL, repository: any UsageImportRepository,
             progress: @Sendable (HistoricalImportReport) async -> Void = { _ in }) async throws -> HistoricalImportReport {
        var report = HistoricalImportReport()
        let files = try ["sessions", "archived_sessions"].flatMap { name in
            try HistoricalJSONLImport.discover(in: home.appendingPathComponent(name, isDirectory: true), report: &report) {
                $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl"
            }
        }
        return try await HistoricalJSONLImport.run(files: files, initialReport: report, provider: providerID,
                                                  format: "codex-rollout-v2", repository: repository, progress: progress) { file, source, resume, report in
            try Self.parse(file, source, resume, &report)
        }
    }

    private static func parse(_ file: HistoricalJSONLFile, _ source: ImportSource, _ resume: UInt64,
                              _ report: inout HistoricalImportReport) throws -> HistoricalJSONLImport.ParsedFile? {
        var parser = CodexRolloutParser(sourceID: source.sourceID)
        var headerRead = false
        var supported = false
        var legacy = false
        var records: [UsageRecord] = []
        let end = try file.readLines { data, position in
            if !headerRead {
                headerRead = true
                supported = data.map { parser.readHeader($0) } ?? false
                return supported
            }

            let isNew = position > resume
            guard let data else {
                if isNew { report.invalidRecords += 1 }
                return true
            }
            switch parser.read(data, importUsage: isNew) {
            case .usage(let record): records.append(record)
            case .legacySummary: legacy = true
            case .invalid: report.invalidRecords += 1
            case .ignored, .metadata: break
            }
            return true
        }

        if headerRead && !supported {
            report.unsupportedFiles += 1
            return nil
        }
        if end < file.size || file.size == 0 { report.incompleteFiles += 1 }
        if resume == 0 && legacy && records.isEmpty {
            report.unsupportedFiles += 1
            return nil
        }
        return .init(end: end, records: records)
    }
}
