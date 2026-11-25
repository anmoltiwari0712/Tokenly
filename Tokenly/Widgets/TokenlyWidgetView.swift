import SwiftUI
import WidgetKit

struct TokenlyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    let entry: WidgetEntry

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)

        Group {
            if let snapshot = entry.snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    switch family {
                    case .systemSmall: singleProvider(palette: palette)
                    case .systemLarge: overview(snapshot.usage, palette: palette)
                    default: providerGrid(palette: palette)
                    }

                    Spacer(minLength: 0)
                    freshness(snapshot)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Tokenly", systemImage: "gauge.with.dots.needle.50percent")
                        .font(.headline)
                    Text("Open Tokenly to load usage.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { palette.background }
        .widgetURL((family == .systemLarge ? TokenlyWidgetLink.overview : .providers).url)
    }

    private func singleProvider(palette: TokenlyPalette) -> some View {
        let provider = entry.providers.first ?? .codex
        let quota = entry.quota(for: provider)
        let remaining = quota?.remaining(at: entry.date)

        return VStack(alignment: .leading, spacing: 6) {
            providerName(provider)
                .font(.caption.weight(.semibold))

            if let remaining {
                Text(percent(remaining))
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                    .accessibilityLabel("\(percent(remaining)) remaining")
                meter(remaining, palette: palette)
            }

            resetLabel(quota)
        }
        .accessibilityElement(children: .combine)
    }

    private func providerGrid(palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if family == .systemMedium {
                Text("Provider quotas")
                    .font(.caption.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }

            if entry.providers.isEmpty {
                Text("Choose providers in Edit Widget.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(entry.providers, id: \.self) { provider in
                    let quota = entry.quota(for: provider)
                    let remaining = quota?.remaining(at: entry.date)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            providerName(provider)
                            Spacer(minLength: 1)
                            if let remaining {
                                Text(percent(remaining))
                                    .monospacedDigit()
                                    .accessibilityLabel("\(percent(remaining)) remaining")
                            }
                        }
                        .font(.caption2.weight(.semibold))

                        meter(remaining, palette: palette)
                        resetLabel(quota)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func overview(_ usage: WidgetUsage, palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Usage overview")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
                tokenMetric("Tokens today", value: usage.todayTokens)
                tokenMetric("Tokens · 7 days", value: usage.weeklyTokens)
            }

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    Text("Top project · 7 days").foregroundStyle(.secondary)
                    Text(usage.weeklyTopProject ?? "Unavailable").lineLimit(1)
                }
                GridRow {
                    Text("Est. API-equivalent · 7 days").foregroundStyle(.secondary)
                    Text((Decimal(usage.weeklyEstimatedValueCents) / 100).formatted(.currency(code: "USD")))
                        .monospacedDigit()
                }
            }
            .font(.caption)

            Divider()
            Link(destination: TokenlyWidgetLink.providers.url) {
                Label("Provider quotas", systemImage: "arrow.up.right")
                    .font(.caption.weight(.semibold))
            }
            providerGrid(palette: palette)
        }
    }

    private func tokenMetric(_ title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.formatted(.number.notation(.compactName)))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .accessibilityLabel("\(value.formatted()) tokens")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func providerName(_ provider: ProviderID) -> some View {
        Label(provider.quotaName, systemImage: provider.quotaSymbol)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private func meter(_ remaining: Int?, palette: TokenlyPalette) -> some View {
        Capsule()
            .fill(.primary.opacity(0.16))
            .overlay(alignment: .leading) {
                if let remaining {
                    GeometryReader { geometry in
                        Capsule()
                            .fill(remaining <= 20 ? Color.orange : palette.accent)
                            .frame(width: geometry.size.width * CGFloat(remaining) / 100)
                    }
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
    }

    private func percent(_ value: Int) -> String {
        (Double(value) / 100).formatted(.percent)
    }

    private func resetLabel(_ quota: WidgetQuota?) -> some View {
        Group {
            if let reset = quota?.resetsAt, reset > entry.date {
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .accessibilityHidden(true)
                    Text(timerInterval: entry.date...reset, countsDown: true)
                        .monospacedDigit()
                        .accessibilityLabel("Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
                }
            } else if quota?.hasReset(at: entry.date) == true {
                Text("Awaiting refresh")
            } else if quota?.remaining(at: entry.date) != nil {
                Text("Reset unavailable")
            } else {
                Text("Unavailable")
            }
        }
        .font(.caption2)
        .lineLimit(1)
        .foregroundStyle(.secondary)
    }

    private func freshness(_ snapshot: WidgetSnapshot) -> some View {
        let stale = entry.date >= snapshot.staleAt
        let update = Calendar.current.isDate(snapshot.updatedAt, inSameDayAs: entry.date)
            ? snapshot.updatedAt.formatted(date: .omitted, time: .shortened)
            : snapshot.updatedAt.formatted(date: .abbreviated, time: .omitted)

        return Text("\(snapshot.isDemo ? "Demo · " : "")\(stale ? "Stale · " : "")\(update)")
            .font(.caption2)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(.secondary)
            .accessibilityLabel("\(snapshot.isDemo ? "Demo data. " : "")\(stale ? "Stale. " : "")Updated \(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))")
    }
}
