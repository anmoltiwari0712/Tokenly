import Foundation

struct UsageQuery: Sendable {
    var interval: DateInterval? = nil
    var providerID: ProviderID? = nil
    var projectID: String? = nil
    var modelID: String? = nil
}

struct ImportSource: Equatable, Sendable {
    let providerID: ProviderID
    let sourceID: String
}

struct ImportCheckpoint: Equatable, Sendable {
    let sourceVersion: String
    let position: Int64
}

struct UsageImportBatch: Sendable {
    let source: ImportSource
    let expectedCheckpoint: ImportCheckpoint?
    let nextCheckpoint: ImportCheckpoint
    let records: [UsageRecord]
}

struct UsageImportResult: Equatable, Sendable {
    let inserted: Int
    let duplicates: Int
}

protocol UsageRepository: Sendable {
    func records(matching query: UsageQuery) async throws -> [UsageRecord]
    func totals(matching query: UsageQuery) async throws -> UsageTotals
}

protocol UsageImportRepository: Sendable {
    func checkpointSources(for provider: ProviderID) async throws -> Set<String>
    func checkpoint(for source: ImportSource) async throws -> ImportCheckpoint?
    func ingest(_ batch: UsageImportBatch) async throws -> UsageImportResult
    func recordProjectSessions(_ sessions: [ProjectSessionKey: ProviderProjectSession]) async throws -> Bool
}

enum UsageStoreError: LocalizedError, Equatable {
    case sqlite(code: Int32, message: String)
    case unsupportedSchema(Int32)
    case invalidRecord
    case invalidCheckpoint
    case checkpointConflict(current: ImportCheckpoint?)
    case corruptData
    case numericOverflow
    case invalidProjectChange

    var errorDescription: String? {
        switch self {
        case .sqlite(let code, let message): "SQLite error \(code): \(message)"
        case .unsupportedSchema(let version): "Unsupported usage database version \(version)."
        case .invalidRecord: "A usage record is invalid or does not belong to the import source."
        case .invalidCheckpoint: "The import checkpoint is invalid or moves backward within the source version."
        case .checkpointConflict: "The import checkpoint changed. Read it again before retrying the import."
        case .corruptData: "The usage database contains an unreadable value."
        case .numericOverflow: "The usage total cannot be represented exactly."
        case .invalidProjectChange: "This project change couldn’t be applied."
        }
    }
}
