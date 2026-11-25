import Foundation

struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let freshnessInterval: TimeInterval = 60 * 60

    let version: Int
    let updatedAt: Date
    let isDemo: Bool
    let quotas: [WidgetQuota]
    let usage: WidgetUsage

    var staleAt: Date { updatedAt.addingTimeInterval(Self.freshnessInterval) }
}

struct WidgetQuota: Codable, Equatable, Sendable {
    let provider: ProviderID
    let remainingPercent: Int?
    let resetsAt: Date?

    func remaining(at date: Date) -> Int? {
        guard let remainingPercent, (0...100).contains(remainingPercent), !hasReset(at: date) else {
            return nil
        }
        return remainingPercent
    }

    func hasReset(at date: Date) -> Bool {
        resetsAt.map { $0 <= date } ?? false
    }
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
}

enum TokenlyWidgetLink: String {
    case overview
    case providers

    var url: URL { URL(string: "tokenly://\(rawValue)")! }

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "tokenly", let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path.isEmpty || parts.path == "/", parts.query == nil, parts.fragment == nil else { return nil }
        self.init(rawValue: host)
    }
}
