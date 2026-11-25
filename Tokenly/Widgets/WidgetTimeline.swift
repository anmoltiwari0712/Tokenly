import AppIntents
import WidgetKit

struct WidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let providers: [ProviderID]

    func quota(for provider: ProviderID) -> WidgetQuota? {
        snapshot?.quotas.first { $0.provider == provider }
    }
}

enum WidgetEntries {
    static func preview(providers: [ProviderID], at date: Date = .now) -> WidgetEntry {
        let quotas = [
            WidgetQuota(provider: .codex, remainingPercent: 72, resetsAt: date.addingTimeInterval(8_400)),
            WidgetQuota(provider: .claudeCode, remainingPercent: 18, resetsAt: date.addingTimeInterval(129_600)),
            WidgetQuota(provider: .antigravity, remainingPercent: 0, resetsAt: date.addingTimeInterval(2_520)),
            WidgetQuota(provider: .geminiCLI, remainingPercent: nil, resetsAt: nil)
        ]
        return WidgetEntry(date: date, snapshot: WidgetSnapshot(
            version: WidgetSnapshot.currentVersion,
            updatedAt: date,
            isDemo: true,
            quotas: quotas,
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
        guard let snapshot = entry.snapshot else { return Timeline(entries: [entry], policy: .never) }

        let resets = snapshot.quotas.filter { entry.providers.contains($0.provider) }.compactMap(\.resetsAt)
        let step: TimeInterval = 5 * 60
        let upcoming = Set(([snapshot.staleAt] + resets).compactMap { date -> Date? in
            let offset = date.timeIntervalSince(entry.date)
            guard offset > 0 else { return nil }
            // Coalesce transitions into entries at least five minutes apart.
            return entry.date.addingTimeInterval((offset / step).rounded(.up) * step)
        })
        let future = upcoming.sorted().map { WidgetEntry(date: $0, snapshot: snapshot, providers: entry.providers) }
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
