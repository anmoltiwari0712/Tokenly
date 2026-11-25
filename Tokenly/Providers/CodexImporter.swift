import Foundation

struct HistoricalImportReport: Equatable, Sendable {
    var filesFound = 0
    var filesChecked = 0
    var unchangedFiles = 0
    var unreadableLocations = 0
    var unsupportedFiles = 0
    var incompleteFiles = 0
    var invalidRecords = 0
    var inserted = 0
    var duplicates = 0
}

protocol HistoricalUsageAdapter: Sendable {
    var providerID: ProviderID { get }

    func run(home: URL, repository: any UsageImportRepository,
             progress: @Sendable (HistoricalImportReport) async -> Void) async throws -> HistoricalImportReport
}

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
        let locations = try discover(in: home, report: &report)
        report.filesFound = locations.count
        await progress(report)

        for url in locations {
            try Task.checkCancellation()
            let source = ImportSource(providerID: providerID, sourceID: CodexRolloutFile.sourceID(for: url))
            let checkpoint = try await repository.checkpoint(for: source)
            let batch: UsageImportBatch?
            do {
                batch = try read(url, source: source, checkpoint: checkpoint, report: &report)
            } catch is CocoaError {
                report.unreadableLocations += 1
                report.filesChecked += 1
                await progress(report)
                continue
            }

            if let batch {
                let result = try await repository.ingest(batch)
                report.inserted += result.inserted
                report.duplicates += result.duplicates
            }
            report.filesChecked += 1
            await progress(report)
        }
        return report
    }

    private func discover(in home: URL, report: inout HistoricalImportReport) throws -> [URL] {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        var paths: [URL] = []
        for name in ["sessions", "archived_sessions"] {
            let directory = home.appendingPathComponent(name, isDirectory: true)
            let values: URLResourceValues
            do {
                values = try directory.resourceValues(forKeys: Set(keys))
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                continue
            } catch {
                report.unreadableLocations += 1
                continue
            }
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                report.unreadableLocations += 1
                continue
            }

            var failures = 0
            if let files = manager.enumerator(at: directory, includingPropertiesForKeys: keys,
                                              options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                              errorHandler: { _, _ in failures += 1; return true }) {
                for case let url as URL in files {
                    try Task.checkCancellation()
                    let kind = try? url.resourceValues(forKeys: Set(keys))
                    if kind?.isSymbolicLink == true { files.skipDescendants() }
                    if kind?.isRegularFile == true, kind?.isSymbolicLink != true,
                       url.lastPathComponent.hasPrefix("rollout-"), url.pathExtension == "jsonl" {
                        paths.append(url)
                    }
                }
                report.unreadableLocations += failures
            } else {
                report.unreadableLocations += 1
            }
        }
        return paths.sorted { $0.path < $1.path }
    }

    private func read(_ url: URL, source: ImportSource, checkpoint: ImportCheckpoint?,
                      report: inout HistoricalImportReport) throws -> UsageImportBatch? {
        let file = try CodexRolloutFile(url: url)
        var resume: UInt64 = 0
        if let checkpoint, let position = UInt64(exactly: checkpoint.position), position <= file.size,
           try file.fingerprint(at: position) == checkpoint.sourceVersion {
            if position == file.size {
                report.unchangedFiles += 1
                return nil
            }
            resume = position
        }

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
        guard end > resume else { return nil }

        let next = ImportCheckpoint(sourceVersion: try file.fingerprint(at: end), position: Int64(end))
        return UsageImportBatch(source: source, expectedCheckpoint: checkpoint, nextCheckpoint: next, records: records)
    }
}
