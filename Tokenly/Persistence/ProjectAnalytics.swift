import Foundation

struct TrackedProject: Identifiable, Equatable, Sendable {
    let id: UUID
    let root: String
    let name: String
    let mergedInto: UUID?
}

struct ProjectSessionKey: Hashable, Sendable {
    let provider: ProviderID
    let session: String
}

enum ProjectSelection: Hashable, Identifiable, Sendable {
    case project(UUID)
    case unassigned

    var id: Self { self }
}

struct ProjectCatalog: Sendable {
    let projects: [TrackedProject]
    let workspaces: [String: UUID]
    let corrections: [ProjectSessionKey: ProjectSelection]
    let redirects: [UUID: UUID]

    func selection(for record: UsageRecord) -> ProjectSelection {
        if let session = record.sessionID,
           let correction = corrections[ProjectSessionKey(provider: record.providerID, session: session)] {
            return correction
        }
        return record.projectID.flatMap { workspaces[$0] }.map(ProjectSelection.project) ?? .unassigned
    }
}

struct ProjectUsage: Sendable {
    private(set) var totals = UsageTotals()
    private(set) var incompleteRequests = 0

    mutating func add(_ record: UsageRecord) throws {
        try totals.add(record)
        if record.reliability == .incomplete || record.tokens.freshInput == nil || record.tokens.output == nil {
            incompleteRequests += 1
        }
    }
}

struct ProjectModelKey: Hashable, Sendable {
    let provider: ProviderID
    let model: String?
}

struct ProjectSessionReport: Identifiable, Sendable {
    let id: ProjectSessionKey
    private(set) var first: Date
    private(set) var last: Date
    private(set) var usage = ProjectUsage()
    private(set) var models: Set<String> = []
    private(set) var workspaces: Set<String> = []

    init(id: ProjectSessionKey, timestamp: Date) {
        self.id = id
        first = timestamp
        last = timestamp
    }

    mutating func add(_ record: UsageRecord) throws {
        try usage.add(record)
        first = min(first, record.timestamp)
        last = max(last, record.timestamp)
        if let model = record.modelID { models.insert(model) }
        if let workspace = record.projectID { workspaces.insert(workspace) }
    }
}

struct ProjectReport: Sendable {
    private(set) var usage = ProjectUsage()
    private(set) var providers: [ProviderID: ProjectUsage] = [:]
    private(set) var models: [ProjectModelKey: ProjectUsage] = [:]
    private(set) var days: [Date: ProjectUsage] = [:]
    private(set) var sessions: [ProjectSessionKey: ProjectSessionReport] = [:]
    private(set) var requestsWithoutSession = 0

    mutating func add(_ record: UsageRecord, calendar: Calendar) throws {
        try usage.add(record)
        try providers[record.providerID, default: ProjectUsage()].add(record)
        let model = ProjectModelKey(provider: record.providerID, model: record.modelID)
        try models[model, default: ProjectUsage()].add(record)
        try days[calendar.startOfDay(for: record.timestamp), default: ProjectUsage()].add(record)
        if let session = record.sessionID {
            let key = ProjectSessionKey(provider: record.providerID, session: session)
            try sessions[key, default: ProjectSessionReport(id: key, timestamp: record.timestamp)].add(record)
        } else {
            requestsWithoutSession += 1
        }
    }
}

struct ProjectReports: Sendable {
    let catalog: ProjectCatalog
    let reports: [ProjectSelection: ProjectReport]
    let today: Date

    func widgetProjects(calendar: Calendar) -> WidgetProjects? {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        let dates = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let items = catalog.projects.filter { $0.mergedInto == nil }.map { project in
            let report = reports[.project(project.id)]
            let daily = dates.map { day -> WidgetProjectDay in
                let usage = report?.days[day]
                return WidgetProjectDay(date: day, tokens: usage == nil ? 0 : usage?.totals.knownTokens)
            }
            let usage = report?.usage
            return WidgetProject(id: project.id, name: project.name, days: daily,
                                 tokens: usage == nil ? 0 : usage?.totals.knownTokens,
                                 requestCount: usage?.totals.requestCount ?? 0,
                                 incomplete: (usage?.incompleteRequests ?? 0) > 0,
                                 estimatedValue: usage?.totals.estimatedCosts.sorted { $0.key < $1.key }.map {
                                     WidgetProjectValue(currencyCode: $0.key, amount: $0.value.amount,
                                                        requestCount: $0.value.recordedRequests)
                                 } ?? [])
        }
        return WidgetProjects(items: items, redirects: catalog.redirects, timeZone: calendar.timeZone,
                              validUntil: tomorrow)
    }
}
