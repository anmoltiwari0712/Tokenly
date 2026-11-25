import Foundation

enum QuotaIndicator: String, CaseIterable, Identifiable {
    case icon = "Icon only"
    case provider = "Provider percentage"
    case percentages = "Multiple percentages"
    case exhaustedCount = "Exhausted count"
    case compact = "Compact indicators"

    var id: Self { self }

    func label(for snapshot: QuotaSnapshot, selectedProvider: ProviderID, at date: Date) -> String? {
        let statuses = ProviderID.allCases.map {
            snapshot.status(for: snapshot.quota(for: $0)?.tightestWindow, at: date)
        }
        func percentage(for provider: ProviderID) -> String {
            let window = snapshot.quota(for: provider)?.tightestWindow
            return snapshot.remaining(for: window, at: date).map { (Double($0) / 100).formatted(.percent) } ?? "—"
        }

        switch self {
        case .icon:
            return nil
        case .provider:
            return percentage(for: selectedProvider)
        case .percentages:
            return ProviderID.allCases.map(percentage).joined(separator: " · ")
        case .exhaustedCount:
            let hasCurrentQuota = statuses.contains { [.healthy, .nearLimit, .exhausted].contains($0) }
            return hasCurrentQuota ? statuses.count { $0 == .exhausted }.formatted() : "—"
        case .compact:
            return statuses.map(\.compactLabel).joined(separator: " ")
        }
    }
}
