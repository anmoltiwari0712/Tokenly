import AppIntents
import WidgetKit

struct WidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let providers: [ProviderID]

    var quotas: QuotaSnapshot { snapshot?.quotas ?? .unavailable }

    func quota(for provider: ProviderID) -> ProviderQuota? {
        quotas.quota(for: provider)
    }
}

enum WidgetEntries {
    static func preview(providers: [ProviderID], at date: Date = .now) -> WidgetEntry {
        let providersWithQuota = [
            ProviderQuota(id: .codex, updatedAt: date, windows: [
                QuotaWindow(id: .primary, remainingPercent: 72, durationMinutes: 300, resetsAt: date.addingTimeInterval(8_400))
            ]),
            ProviderQuota(id: .claudeCode, updatedAt: date, windows: [
                QuotaWindow(id: .primary, remainingPercent: 18, durationMinutes: 10_080, resetsAt: date.addingTimeInterval(129_600))
            ]),
            ProviderQuota(id: .antigravity, updatedAt: date, windows: [
                QuotaWindow(id: .primary, remainingPercent: 0, durationMinutes: 300, resetsAt: date.addingTimeInterval(2_520))
            ])
        ]
        return WidgetEntry(date: date, snapshot: WidgetSnapshot(
            version: WidgetSnapshot.currentVersion,
            isDemo: true,
            quotas: QuotaSnapshot(providers: providersWithQuota),
            usage: WidgetUsage(todayTokens: 1_246_000, weeklyTokens: 5_729_000,
                               weeklyTopProject: "Tokenly", weeklyEstimatedValueCents: 732)
        ), providers: providers)
    }

    static func current(providers: [ProviderID], isPreview: Bool = false, at date: Date = .now) -> WidgetEntry {
        let snapshot = WidgetSnapshotStore.sharedFile().flatMap(WidgetSnapshotStore.load)
        if snapshot == nil && isPreview { return preview(providers: providers, at: date) }
        return WidgetEntry(date: date, snapshot: snapshot, providers: providers)
    }

    static func timeline(starting entry: WidgetEntry) -> Timeline<WidgetEntry> {
        let dates = entry.quotas.transitions(after: entry.date, for: entry.providers)
        let future = dates.map { WidgetEntry(date: $0, snapshot: entry.snapshot, providers: entry.providers) }
        return Timeline(entries: [entry] + future, policy: .never)
    }
}

struct ProviderWidgetTimeline<Intent: WidgetConfigurationIntent & ProviderSelectionIntent>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntries.preview(providers: Intent().selectedProviders)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> WidgetEntry {
        WidgetEntries.current(providers: configuration.selectedProviders, isPreview: context.isPreview)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<WidgetEntry> {
        WidgetEntries.timeline(starting: WidgetEntries.current(providers: configuration.selectedProviders))
    }
}

struct OverviewWidgetTimeline: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntries.preview(providers: ProviderID.allCases)
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) {
        completion(WidgetEntries.current(providers: ProviderID.allCases, isPreview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        completion(WidgetEntries.timeline(starting: WidgetEntries.current(providers: ProviderID.allCases)))
    }
}
