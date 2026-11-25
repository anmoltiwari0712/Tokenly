import SwiftUI
import WidgetKit

@main
struct TokenlyWidgets: WidgetBundle {
    var body: some Widget {
        SingleProviderWidget()
        MultipleProvidersWidget()
        UsageOverviewWidget()
        ProjectTrackerWidget()
    }
}

private struct SingleProviderWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: TokenlyWidgetKind.provider.rawValue,
                               intent: SingleProviderIntent.self,
                               provider: ProviderWidgetTimeline<SingleProviderIntent>()) { entry in
            TokenlyWidgetView(entry: entry)
        }
        .configurationDisplayName("Provider Quota")
        .description("Remaining allowance and reset time for a provider.")
        .supportedFamilies([.systemSmall])
    }
}

private struct MultipleProvidersWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: TokenlyWidgetKind.providers.rawValue,
                               intent: MultipleProvidersIntent.self,
                               provider: ProviderWidgetTimeline<MultipleProvidersIntent>()) { entry in
            TokenlyWidgetView(entry: entry)
        }
        .configurationDisplayName("Provider Quotas")
        .description("Track remaining allowances and resets for up to four providers.")
        .supportedFamilies([.systemMedium])
    }
}

private struct UsageOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TokenlyWidgetKind.overview.rawValue, provider: OverviewWidgetTimeline()) { entry in
            TokenlyWidgetView(entry: entry)
        }
        .configurationDisplayName("Usage Overview")
        .description("Token usage, estimated API-equivalent value, and provider quotas.")
        .supportedFamilies([.systemLarge])
    }
}
