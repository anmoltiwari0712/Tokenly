import Foundation

struct ProviderQuota: Identifiable {
    let id: ProviderID
    let remainingPercent: Int?
    let window: String?
    let resetsAt: Date?

    var percentLabel: String {
        remainingPercent.map { (Double($0) / 100).formatted(.percent) } ?? "—"
    }

    var status: QuotaStatus {
        guard let remainingPercent else { return .unavailable }
        if remainingPercent == 0 { return .exhausted }
        return remainingPercent <= 20 ? .nearLimit : .healthy
    }
}

enum QuotaStatus: String {
    case healthy = "Healthy"
    case nearLimit = "Near limit"
    case exhausted = "Exhausted"
    case unavailable = "Unavailable"

    var symbol: String {
        switch self {
        case .healthy: "checkmark.circle.fill"
        case .nearLimit: "exclamationmark.circle.fill"
        case .exhausted: "xmark.circle.fill"
        case .unavailable: "minus.circle"
        }
    }

    var compactLabel: String {
        switch self {
        case .healthy: "●"
        case .nearLimit: "◐"
        case .exhausted: "○"
        case .unavailable: "–"
        }
    }
}

struct QuotaSnapshot {
    let updatedAt: Date
    let providers: [ProviderQuota]

    func upcomingResets(after date: Date) -> [(quota: ProviderQuota, reset: Date)] {
        providers.compactMap { quota in
            guard let reset = quota.resetsAt, reset > date else { return nil }
            return (quota, reset)
        }
        .sorted { $0.reset < $1.reset }
    }
}

struct DemoQuotaFeed {
    private let startedAt: Date
    private(set) var snapshot: QuotaSnapshot

    init(now: Date = .now) {
        startedAt = now
        snapshot = Self.makeSnapshot(startedAt: now, updatedAt: now)
    }

    mutating func refresh(at date: Date = .now) {
        snapshot = Self.makeSnapshot(startedAt: startedAt, updatedAt: date)
    }

    private static func makeSnapshot(startedAt: Date, updatedAt: Date) -> QuotaSnapshot {
        func sample(_ provider: ProviderID, percent: Int, window: String,
                    duration: TimeInterval, firstResetAfter: TimeInterval) -> ProviderQuota {
            let firstReset = startedAt.addingTimeInterval(firstResetAfter)
            let elapsed = updatedAt.timeIntervalSince(firstReset)
            let resetCount = max(0, (elapsed / duration).rounded(.down) + 1)
            return ProviderQuota(
                id: provider,
                remainingPercent: resetCount > 0 ? 100 : percent,
                window: window,
                resetsAt: firstReset.addingTimeInterval(resetCount * duration)
            )
        }

        return QuotaSnapshot(updatedAt: updatedAt, providers: [
            sample(.codex, percent: 72, window: "5-hour window", duration: 18_000, firstResetAfter: 8_400),
            sample(.claudeCode, percent: 18, window: "Weekly window", duration: 604_800, firstResetAfter: 129_600),
            sample(.antigravity, percent: 0, window: "5-hour window", duration: 18_000, firstResetAfter: 2_520),
            ProviderQuota(id: .geminiCLI, remainingPercent: nil, window: nil, resetsAt: nil)
        ])
    }
}

extension ProviderID {
    var quotaName: String {
        switch self {
        case .codex: "Codex"
        case .claudeCode: "Claude Code"
        case .antigravity: "Antigravity"
        case .geminiCLI: "Gemini CLI"
        }
    }

    var quotaSymbol: String {
        switch self {
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .claudeCode: "asterisk"
        case .antigravity: "sparkles"
        case .geminiCLI: "terminal"
        }
    }
}
