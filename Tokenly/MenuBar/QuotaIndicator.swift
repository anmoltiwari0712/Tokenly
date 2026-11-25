enum QuotaIndicator: String, CaseIterable, Identifiable {
    case icon = "Icon only"
    case provider = "Provider percentage"
    case percentages = "Multiple percentages"
    case exhaustedCount = "Exhausted count"
    case compact = "Compact indicators"

    var id: Self { self }

    func label(for snapshot: QuotaSnapshot, selectedProvider: ProviderID) -> String? {
        switch self {
        case .icon:
            nil
        case .provider:
            snapshot.providers.first { $0.id == selectedProvider }?.percentLabel ?? "—"
        case .percentages:
            snapshot.providers.map(\.percentLabel).joined(separator: " · ")
        case .exhaustedCount:
            snapshot.providers.count { $0.status == .exhausted }.formatted()
        case .compact:
            snapshot.providers.map { $0.status.compactLabel }.joined(separator: " ")
        }
    }
}
