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
        let window = entry.window(for: provider)
        let remaining = entry.quotas.remaining(for: window, at: entry.date)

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

            if let window, remaining != nil {
                Text(window.title).font(.caption2).foregroundStyle(.secondary)
            }
            resetLabel(window)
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
                    let window = entry.window(for: provider)
                    let remaining = entry.quotas.remaining(for: window, at: entry.date)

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

                        if remaining != nil { meter(remaining, palette: palette) }
                        HStack(spacing: 6) {
                            if let window, remaining != nil {
                                Text(window.title)
                                    .font(.caption2)
                                    .lineLimit(1)
                                    .foregroundStyle(.secondary)
                            }
                            resetLabel(window)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func overview(_ usage: WidgetUsage?, palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Usage overview")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if let usage {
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
            } else {
                Text("Usage summary unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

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

    private func resetLabel(_ window: QuotaWindow?) -> some View {
        let status = entry.quotas.status(for: window, at: entry.date)
        return Group {
            if entry.quotas.remaining(for: window, at: entry.date) != nil {
                if let reset = window?.resetsAt, reset > entry.date {
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                            .accessibilityHidden(true)
                        Text(timerInterval: entry.date...reset, countsDown: true)
                            .monospacedDigit()
                            .accessibilityLabel("Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
                    }
                } else {
                    Text("Reset unavailable")
                }
            } else {
                Text(status.rawValue)
            }
        }
        .font(.caption2)
        .lineLimit(1)
        .foregroundStyle(.secondary)
    }

    private func freshness(_ snapshot: WidgetSnapshot) -> some View {
        Group {
            if let updatedAt = snapshot.quotas.updatedAt {
                let stale = snapshot.quotas.staleAt.map { $0 <= entry.date } ?? false
                let update = Calendar.current.isDate(updatedAt, inSameDayAs: entry.date)
                    ? updatedAt.formatted(date: .omitted, time: .shortened)
                    : updatedAt.formatted(date: .abbreviated, time: .omitted)
                Text("\(snapshot.isDemo ? "Demo · " : "")\(stale ? "Stale · " : "")\(update)")
                    .accessibilityLabel("\(snapshot.isDemo ? "Demo data. " : "")\(stale ? "Stale. " : "")Updated \(updatedAt.formatted(date: .abbreviated, time: .shortened))")
            }
        }
        .font(.caption2)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(.secondary)
    }
}
