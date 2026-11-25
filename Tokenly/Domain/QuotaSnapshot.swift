import Foundation

struct QuotaWindow: Codable, Equatable, Identifiable, Sendable {
    enum Slot: String, Codable, Sendable {
        case primary
        case secondary
    }

    let id: Slot
    let remainingPercent: Int
    let durationMinutes: Int?
    let resetsAt: Date?

    var title: String {
        guard let durationMinutes else {
            return id == .primary ? "Primary window" : "Secondary window"
        }
        switch durationMinutes {
        case 10_080: return "Weekly window"
        case let minutes where minutes.isMultiple(of: 1_440): return "\(minutes / 1_440)-day window"
        case let minutes where minutes.isMultiple(of: 60): return "\(minutes / 60)-hour window"
        default: return "\(durationMinutes)-minute window"
        }
    }

    var status: QuotaStatus {
        if remainingPercent == 0 { return .exhausted }
        return remainingPercent <= 20 ? .nearLimit : .healthy
    }
}

enum QuotaStatus: String {
    case healthy = "Healthy"
    case nearLimit = "Near limit"
    case exhausted = "Exhausted"
    case unavailable = "Unavailable"
    case awaitingRefresh = "Awaiting refresh"
    case stale = "Stale"

    var symbol: String {
        switch self {
        case .healthy: "checkmark.circle.fill"
        case .nearLimit: "exclamationmark.circle.fill"
        case .exhausted: "xmark.circle.fill"
        case .unavailable: "minus.circle"
        case .awaitingRefresh, .stale: "clock.arrow.circlepath"
        }
    }

    var compactLabel: String {
        switch self {
        case .healthy: "●"
        case .nearLimit: "◐"
        case .exhausted: "○"
        case .unavailable, .awaitingRefresh, .stale: "–"
        }
    }
}

struct ProviderQuota: Codable, Equatable, Identifiable, Sendable {
    let id: ProviderID
    let windows: [QuotaWindow]

    // Keep the selected window stable at its reset boundary until the next observation.
    var tightestWindow: QuotaWindow? {
        windows.min { $0.remainingPercent < $1.remainingPercent }
    }
}

struct QuotaSnapshot: Codable, Equatable, Sendable {
    static let freshnessInterval: TimeInterval = 15 * 60
    static let unavailable = Self(updatedAt: nil, providers: [])

    let updatedAt: Date?
    let providers: [ProviderQuota]

    var staleAt: Date? { updatedAt?.addingTimeInterval(Self.freshnessInterval) }

    func quota(for provider: ProviderID) -> ProviderQuota? {
        providers.first { $0.id == provider }
    }

    func status(for window: QuotaWindow?, at date: Date) -> QuotaStatus {
        guard let window, let updatedAt, let staleAt, date >= updatedAt,
              (0...100).contains(window.remainingPercent) else { return .unavailable }
        if date >= staleAt { return .stale }
        if let reset = window.resetsAt, reset <= date { return .awaitingRefresh }
        return window.status
    }

    func remaining(for window: QuotaWindow?, at date: Date) -> Int? {
        switch status(for: window, at: date) {
        case .healthy, .nearLimit, .exhausted: window?.remainingPercent
        case .unavailable, .awaitingRefresh, .stale: nil
        }
    }

    func upcomingResets(after date: Date) -> [(provider: ProviderID, window: QuotaWindow, reset: Date)] {
        providers.flatMap { provider in
            provider.windows.compactMap { window in
                guard let reset = window.resetsAt, reset > date,
                      remaining(for: window, at: date) != nil else { return nil }
                return (provider.id, window, reset)
            }
        }
        .sorted { $0.reset < $1.reset }
    }

    func transitions(after date: Date, for providers: [ProviderID] = ProviderID.allCases) -> [Date] {
        guard let staleAt, staleAt > date else { return [] }
        let resets = upcomingResets(after: date).filter { providers.contains($0.provider) && $0.reset < staleAt }
        return Array(Set(resets.map(\.reset) + [staleAt])).sorted()
    }

    func alerts(since previous: Self) -> [QuotaWindow] {
        guard let date = updatedAt, date > (previous.updatedAt ?? .distantFuture) else { return [] }
        let before = previous.quota(for: .codex)?.windows ?? []
        return (quota(for: .codex)?.windows ?? []).filter { window in
            guard let old = before.first(where: { $0.id == window.id }),
                  old.durationMinutes == window.durationMinutes, old.resetsAt == window.resetsAt,
                  previous.remaining(for: old, at: date) != nil,
                  remaining(for: window, at: date) != nil else { return false }
            return (old.status == .healthy && window.status == .nearLimit)
                || (old.status != .exhausted && window.status == .exhausted)
        }
    }
}
