import Foundation

struct QuotaWindow: Codable, Equatable, Identifiable, Sendable {
    enum Slot: Codable, Hashable, Sendable {
        case primary
        case secondary
        case named(String)
    }

    let id: Slot
    let remainingPercent: Double
    let durationMinutes: Int?
    let resetsAt: Date?
    var scope: String? = nil
    var reportedWindow: String? = nil

    var title: String {
        let window: String
        if let reportedWindow {
            window = reportedWindow
        } else if let durationMinutes {
            switch durationMinutes {
            case 10_080: window = "Weekly window"
            case let minutes where minutes.isMultiple(of: 1_440): window = "\(minutes / 1_440)-day window"
            case let minutes where minutes.isMultiple(of: 60): window = "\(minutes / 60)-hour window"
            default: window = "\(durationMinutes)-minute window"
            }
        } else {
            window = id == .primary ? "Primary window" : "Secondary window"
        }
        return scope.map { "\($0) · \(window)" } ?? window
    }

    var percentLabel: String {
        if remainingPercent > 0 && remainingPercent < 0.01 { return "<0.01%" }
        return (remainingPercent / 100).formatted(.percent.precision(.fractionLength(0...2)))
    }

    var status: QuotaStatus { status(warningPercent: 20) }

    func status(warningPercent: Int) -> QuotaStatus {
        if remainingPercent == 0 { return .exhausted }
        return remainingPercent <= Double(warningPercent) ? .nearLimit : .healthy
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
    let updatedAt: Date
    let windows: [QuotaWindow]

    var warningPercent: Int? = nil

    var staleAt: Date { updatedAt.addingTimeInterval(QuotaSnapshot.freshnessInterval) }

    // Keep the selected window stable at its reset boundary until the next observation.
    var tightestWindow: QuotaWindow? {
        windows.min { $0.remainingPercent < $1.remainingPercent }
    }

    func status(for window: QuotaWindow?, at date: Date) -> QuotaStatus {
        guard let window, date >= updatedAt, (0...100).contains(window.remainingPercent) else { return .unavailable }
        if date >= staleAt { return .stale }
        if let reset = window.resetsAt, reset <= date { return .awaitingRefresh }
        return window.status(warningPercent: warningPercent ?? 20)
    }

    func remaining(for window: QuotaWindow?, at date: Date) -> Double? {
        switch status(for: window, at: date) {
        case .healthy, .nearLimit, .exhausted: window?.remainingPercent
        case .unavailable, .awaitingRefresh, .stale: nil
        }
    }
}

struct QuotaSnapshot: Codable, Equatable, Sendable {
    static let freshnessInterval: TimeInterval = 15 * 60
    static let unavailable = Self(providers: [])

    let providers: [ProviderQuota]

    func quota(for provider: ProviderID) -> ProviderQuota? {
        providers.first { $0.id == provider }
    }

    func replacing(_ provider: ProviderID, with observation: ProviderQuota?) -> Self {
        var updated = providers.filter { $0.id != provider }
        if let observation { updated.append(observation) }
        return Self(providers: updated.sorted { $0.id.rawValue < $1.id.rawValue })
    }

    func upcomingResets(after date: Date) -> [(provider: ProviderID, window: QuotaWindow, reset: Date)] {
        providers.flatMap { provider in
            provider.windows.compactMap { window in
                guard let reset = window.resetsAt, reset > date,
                      provider.remaining(for: window, at: date) != nil else { return nil }
                return (provider.id, window, reset)
            }
        }
        .sorted { $0.reset < $1.reset }
    }

    func transitions(after date: Date, for selection: [ProviderID] = ProviderID.allCases) -> [Date] {
        let upcoming = providers.filter { selection.contains($0.id) && $0.staleAt > date }
        let expiry = Dictionary(uniqueKeysWithValues: upcoming.map { ($0.id, $0.staleAt) })
        let resets = upcomingResets(after: date).filter { entry in
            expiry[entry.provider].map { entry.reset < $0 } ?? false
        }
        return Array(Set(resets.map(\.reset) + Array(expiry.values))).sorted()
    }

    func alerts(since previous: Self, for provider: ProviderID = .codex) -> [QuotaWindow] {
        guard let current = quota(for: provider), let oldQuota = previous.quota(for: provider),
              current.updatedAt > oldQuota.updatedAt else { return [] }
        let date = current.updatedAt
        return current.windows.filter { window in
            guard let old = oldQuota.windows.first(where: { $0.id == window.id }),
                  old.durationMinutes == window.durationMinutes, old.resetsAt == window.resetsAt,
                  oldQuota.remaining(for: old, at: date) != nil,
                  current.remaining(for: window, at: date) != nil else { return false }
            let warning = current.warningPercent ?? 20
            let before = old.status(warningPercent: warning), after = window.status(warningPercent: warning)
            return (before == .healthy && after == .nearLimit) || (before != .exhausted && after == .exhausted)
        }
    }
}
