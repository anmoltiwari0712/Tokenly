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

struct ProviderProjectSession: Equatable, Sendable {
    let workspace: String?
    let lastActivity: Date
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
    let providerSessions: [ProjectSessionKey: ProviderProjectSession]

    func selection(for record: UsageRecord) -> ProjectSelection {
        let key = record.sessionID.map { ProjectSessionKey(provider: record.providerID, session: $0) }
        if let key, let correction = corrections[key] { return correction }
        if let id = record.projectID.flatMap({ workspaces[$0] }) { return .project(id) }
        return key.flatMap { selection(for: $0, session: providerSessions[$0]) } ?? .unassigned
    }

    func selection(for key: ProjectSessionKey, session: ProviderProjectSession?) -> ProjectSelection? {
        corrections[key] ?? session?.workspace.flatMap { workspaces[$0] }.map(ProjectSelection.project)
    }
}

struct ProjectDirectoryActivity: Sendable {
    private(set) var lastActivity: Date?
    private(set) var providers = Set<ProviderID>()
    private(set) var totals = UsageTotals()

    mutating func note(_ provider: ProviderID, at date: Date) {
        lastActivity = max(date, lastActivity ?? date)
        providers.insert(provider)
    }

    private(set) var dailyTotals: [Date: UsageTotals] = [:]

    mutating func add(_ record: UsageRecord, calendar: Calendar) throws {
        try totals.add(record, includeCatalogEstimate: true)
        try dailyTotals[calendar.startOfDay(for: record.timestamp), default: UsageTotals()].add(record)
        note(record.providerID, at: record.timestamp)
    }
}

struct ProjectDirectoryEntry: Identifiable, Sendable {
    let id: ProjectSelection
    let name: String
    let activity: ProjectDirectoryActivity

    static func sorted(catalog: ProjectCatalog, activity: [ProjectSelection: ProjectDirectoryActivity]) -> [Self] {
        var entries = catalog.projects.filter { $0.mergedInto == nil }.map { project in
            let id = ProjectSelection.project(project.id)
            return Self(id: id, name: project.name, activity: activity[id] ?? ProjectDirectoryActivity())
        }.sorted { ($0.activity.lastActivity ?? .distantPast) > ($1.activity.lastActivity ?? .distantPast) }
        if let unknown = activity[.unassigned] {
            entries.append(Self(id: .unassigned, name: "Unassigned", activity: unknown))
        }
        return entries
    }
}

struct ProjectUsage: Sendable {
    private(set) var totals = UsageTotals()
    private(set) var incompleteRequests = 0

    mutating func add(_ record: UsageRecord) throws {
        try totals.add(record, includeCatalogEstimate: true)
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
    }

    mutating func noteActivity(_ date: Date) { last = max(last, date) }
}

struct ProjectReport: Sendable {
    private(set) var usage = ProjectUsage()
    private(set) var providers: [ProviderID: ProjectUsage] = [:]
    private(set) var models: [ProjectModelKey: ProjectUsage] = [:]
    private(set) var days: [Date: ProjectUsage] = [:]
    private(set) var sessions: [ProjectSessionKey: ProjectSessionReport] = [:]
    private(set) var requestsWithoutSession = 0

    mutating func noteSession(_ key: ProjectSessionKey, at date: Date) {
        sessions[key, default: ProjectSessionReport(id: key, timestamp: date)].noteActivity(date)
        if providers[key.provider] == nil { providers[key.provider] = ProjectUsage() }
    }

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
