import Foundation

struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 4

    let version: Int
    let isDemo: Bool
    let quotas: QuotaSnapshot
    let usage: WidgetUsage?
    var projects: WidgetProjects? = nil
}

struct WidgetProjects: Codable, Equatable, Sendable {
    let items: [WidgetProject]
    let redirects: [UUID: UUID]
    let timeZone: TimeZone
    let validUntil: Date

    func project(for id: UUID) -> WidgetProject? {
        let current = redirects[id] ?? id
        return items.first { $0.id == current }
    }
}

struct WidgetProject: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let days: [WidgetProjectDay]
    let tokens: Int64?
    let requestCount: Int
    let incomplete: Bool
    let estimatedValue: [WidgetProjectValue]
}

struct WidgetProjectDay: Codable, Equatable, Sendable {
    let date: Date
    let tokens: Int64?
}

struct WidgetProjectValue: Codable, Equatable, Sendable {
    let currencyCode: String
    let amount: Decimal
    let requestCount: Int
}

struct WidgetUsage: Codable, Equatable, Sendable {
    let todayTokens: Int
    let weeklyTokens: Int
    let weeklyTopProject: String?
    let weeklyEstimatedValueCents: Int
}

enum WidgetSnapshotStore {
    static func sharedFile() -> URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TokenlyAppGroup") as? String,
              !group.isEmpty, !group.hasPrefix("$(") else { return nil }

        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("widget-snapshot.json")
    }

    static func load(from file: URL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              snapshot.version == WidgetSnapshot.currentVersion else { return nil }
        return snapshot
    }

    static func write(_ snapshot: WidgetSnapshot, to file: URL) throws {
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
    }
}

enum TokenlyWidgetKind: String, CaseIterable {
    case provider = "TokenlyProviderQuota"
    case providers = "TokenlyProviderQuotas"
    case overview = "TokenlyUsageOverview"
    case project = "TokenlyProjectTracker"
}

enum TokenlyWidgetLink: Equatable {
    case overview
    case providers
    case project(UUID?)

    var url: URL {
        switch self {
        case .overview: URL(string: "tokenly://overview")!
        case .providers: URL(string: "tokenly://providers")!
        case .project(let id): URL(string: "tokenly://projects" + (id.map { "/\($0.uuidString)" } ?? ""))!
        }
    }

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "tokenly", let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        let isRoot = parts.path.isEmpty || parts.path == "/"
        switch host {
        case "overview" where isRoot: self = .overview
        case "providers" where isRoot: self = .providers
        case "projects" where isRoot: self = .project(nil)
        case "projects":
            guard let id = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
            self = .project(id)
        default: return nil
        }
    }
}
