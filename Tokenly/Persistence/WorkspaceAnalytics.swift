import Foundation

/// A single filtered read supplies the overview and both explorers.
struct WorkspaceAnalytics: Sendable {
    var usage = ProjectUsage()
    var agents: [ProviderID: ProjectUsage] = [:]
    var models: [ProjectModelKey: ProjectUsage] = [:]
    var sessions: [ProjectSessionKey: ProjectSessionReport] = [:]
    var sessionProjects: [ProjectSessionKey: Set<ProjectSelection>] = [:]
    var projects: [ProjectSelection: ProjectUsage] = [:]
    var projectProviders: [ProjectSelection: Set<ProviderID>] = [:]
    var names: [UUID: String]
    var buckets: [Date: UsageTotals] = [:]
    var history: [Date: [ProviderID: UsageTotals]] = [:]
    var first: Date?
    var requestsWithoutSession = 0

    func projectName(_ selection: ProjectSelection) -> String {
        if case .project(let id) = selection { return names[id] ?? "Unknown project" }
        return "Unassigned"
    }

    mutating func add(_ record: UsageRecord, project: ProjectSelection, bucket: Date, historyBucket: Date) throws {
        try usage.add(record)
        try agents[record.providerID, default: ProjectUsage()].add(record)
        try models[ProjectModelKey(provider: record.providerID, model: record.modelID), default: ProjectUsage()].add(record)
        projectProviders[project, default: []].insert(record.providerID)
        try projects[project, default: ProjectUsage()].add(record)
        if let session = record.sessionID {
            let key = ProjectSessionKey(provider: record.providerID, session: session)
            try sessions[key, default: ProjectSessionReport(id: key, timestamp: record.timestamp)].add(record)
            sessionProjects[key, default: []].insert(project)
        } else {
            requestsWithoutSession += 1
        }
        try buckets[bucket, default: UsageTotals()].add(record, includeCatalogEstimate: true)
        try history[historyBucket, default: [:]][record.providerID, default: UsageTotals()].add(record, includeCatalogEstimate: true)
        first = min(first ?? record.timestamp, record.timestamp)
    }
}
