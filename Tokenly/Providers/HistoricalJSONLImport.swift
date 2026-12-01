import Foundation

struct HistoricalImportReport: Equatable, Sendable {
    var missingPreviousFiles = 0
    var filesWithSkippedRecords = 0
    var filesFound = 0
    var filesChecked = 0
    var unchangedFiles = 0
    var unreadableLocations = 0
    var unsupportedFiles = 0
    var incompleteFiles = 0
    var invalidRecords = 0
    var inserted = 0
    var duplicates = 0
    var projectMetadataChanged = false
    var healthLabel: String {
        if unreadableLocations > 0 { return "Some history could not be read" }
        if unsupportedFiles > 0 { return "Unsupported or unmetered history" }
        if filesWithSkippedRecords > 0 || invalidRecords > 0 { return "Partial coverage · skipped records" }
        if missingPreviousFiles > 0 { return "Previously imported files absent" }
        if filesFound == 0 { return "No matching history found" }
        if incompleteFiles > 0 { return "Waiting for complete records" }
        if inserted > 0 { return "Imported new usage" }
        return "No new usage"
    }

}

protocol HistoricalUsageAdapter: Sendable {
    var providerID: ProviderID { get }

    func run(home: URL, repository: any UsageImportRepository,
             progress: @Sendable (HistoricalImportReport) async -> Void) async throws -> HistoricalImportReport
}

enum HistoricalJSONLImport {
    struct ParsedFile {
        let end: UInt64
        let records: [UsageRecord]
    }

    static func timestamp(_ value: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }

    static func workspace(_ path: String?) -> String? {
        guard let path, path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }

    static func discover(in directory: URL, atDepth depth: Int? = nil, report: inout HistoricalImportReport,
                         include: (URL) -> Bool) throws -> [URL] {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        let values: URLResourceValues
        do {
            values = try directory.resourceValues(forKeys: keys)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        } catch {
            report.unreadableLocations += 1
            return []
        }
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            report.unreadableLocations += 1
            return []
        }

        var failures = 0
        guard let files = manager.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                             errorHandler: { _, _ in failures += 1; return true }) else {
            report.unreadableLocations += 1
            return []
        }
        var paths: [URL] = []
        for case let url as URL in files {
            try Task.checkCancellation()
            let kind = try? url.resourceValues(forKeys: keys)
            if kind?.isSymbolicLink == true || (kind?.isDirectory == true && files.level == depth) {
                files.skipDescendants()
            }
            if (depth == nil || files.level == depth), kind?.isRegularFile == true,
               kind?.isSymbolicLink != true, include(url) { paths.append(url) }
        }
        report.unreadableLocations += failures
        return paths
    }

    static func run(files: [URL], initialReport: HistoricalImportReport, provider: ProviderID, format: String,
                    repository: any UsageImportRepository,
                    progress: @Sendable (HistoricalImportReport) async -> Void,
                    parse: @Sendable (HistoricalJSONLFile, ImportSource, UInt64, inout HistoricalImportReport) throws -> ParsedFile?)
        async throws -> HistoricalImportReport {
        var report = initialReport
        let previous = try await repository.checkpointSources(for: provider)
        report.missingPreviousFiles = previous.subtracting(files.map(HistoricalJSONLFile.sourceID)).count
        report.filesFound = files.count
        await progress(report)

        for url in files.sorted(by: { $0.path < $1.path }) {
            try Task.checkCancellation()
            let source = ImportSource(providerID: provider, sourceID: HistoricalJSONLFile.sourceID(for: url))
            let checkpoint = try await repository.checkpoint(for: source)
            let batch: UsageImportBatch?
            do {
                let file = try HistoricalJSONLFile(url: url, format: "coverage-v1:" + format)
                var hasSkippedRecords = false
                let invalidBefore = report.invalidRecords
                var resume: UInt64 = 0
                if let checkpoint, let position = UInt64(exactly: checkpoint.position), position <= file.size {
                    let fingerprint = try file.fingerprint(at: position)
                    hasSkippedRecords = checkpoint.sourceVersion == fingerprint + ":partial"
                    if hasSkippedRecords || checkpoint.sourceVersion == fingerprint { resume = position }
                }
                if checkpoint != nil && resume == file.size && file.size > 0 {
                    report.unchangedFiles += 1
                    batch = nil
                } else if let parsed = try parse(file, source, resume, &report), parsed.end > resume {
                    hasSkippedRecords = hasSkippedRecords || report.invalidRecords > invalidBefore
                    let fingerprint = try file.fingerprint(at: parsed.end)
                    let next = ImportCheckpoint(sourceVersion: fingerprint + (hasSkippedRecords ? ":partial" : ""), position: Int64(parsed.end))
                    batch = UsageImportBatch(source: source, expectedCheckpoint: checkpoint, nextCheckpoint: next, records: parsed.records)
                } else {
                    batch = nil
                }
                if hasSkippedRecords { report.filesWithSkippedRecords += 1 }
            } catch is CocoaError {
                report.unreadableLocations += 1
                batch = nil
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
}
