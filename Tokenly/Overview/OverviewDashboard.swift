import SwiftUI

struct OverviewDashboard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var range: OverviewRange
    private let demo = OverviewDemoData()

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let summary = demo.summary(for: range)

        VStack(alignment: .leading, spacing: 16) {
            Label("Demo data", systemImage: "flask").font(.callout.weight(.semibold))
            demoUsage(summary, palette: palette)
        }
    }

    private func demoUsage(_ summary: OverviewDemoData.Summary, palette: TokenlyPalette) -> some View {
        Group {
            OverviewUsageChart(range: range, buckets: demo.buckets(for: range), dateLabel: dateLabel, total: summary.tokens)
                .id(range)
            tokenTotals(palette: palette)
            Divider()

            metricColumns {
                activity(summary, palette: palette)
            } costs: {
                costs(summary, palette: palette)
            }
        }
    }

    private func metricColumns<Activity: View, Costs: View>(
        @ViewBuilder activity: () -> Activity, @ViewBuilder costs: () -> Costs
    ) -> some View {
        let activity = activity().accessibilityElement(children: .contain)
        let costs = costs().accessibilityElement(children: .contain)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 28) {
                activity.frame(minWidth: 220)
                costs.frame(minWidth: 220)
            }
            VStack(alignment: .leading, spacing: 16) {
                activity
                Divider()
                costs
            }
        }
    }

    private var dateLabel: String {
        if range == .today {
            return demo.today.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        }
        return (demo.startDate(for: range)..<demo.today)
            .formatted(.interval.year().month(.abbreviated).day())
    }

    private func tokenTotals(palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Token totals")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            ViewThatFits(in: .horizontal) {
                totalColumns(OverviewRange.allCases, palette: palette)

                VStack(spacing: 12) {
                    totalColumns([.today, .week], palette: palette)
                    totalColumns([.month, .allTime], palette: palette)
                }
            }
        }
    }

    private func totalColumns(_ ranges: [OverviewRange], palette: TokenlyPalette) -> some View {
        HStack(spacing: 12) {
            ForEach(ranges) { range in
                VStack(alignment: .leading, spacing: 4) {
                    Text(range.rawValue)
                        .font(.caption)
                        .foregroundStyle(palette.mutedText)

                    Text(demo.summary(for: range).tokens.formatted())
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .frame(minWidth: 105, maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func activity(_ summary: OverviewDemoData.Summary, palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Activity")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            OverviewMetric("Active providers", summary.activeProviders.formatted(), palette: palette)
            OverviewMetric("Active projects", summary.activeProjects.formatted(), palette: palette)
            OverviewMetric("Most-used model", summary.topModel ?? "Unavailable", palette: palette)
            OverviewMetric("Most-active project", summary.topProject ?? "Unavailable", palette: palette)
        }
    }

    private func costs(_ summary: OverviewDemoData.Summary, palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Costs and credits")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            OverviewMetric("Estimated API-equivalent value", usd(summary.estimatedValueCents), palette: palette)
            OverviewMetric("Actual API spending", usd(summary.apiSpendingCents), palette: palette)
            OverviewMetric("Available API credits", usd(demo.availableCreditsCents), palette: palette)
        }
    }

    private func usd(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "USD"))
    }
}

private struct OverviewMetric: View {
    let label: String
    let value: String
    let palette: TokenlyPalette

    init(_ label: String, _ value: String, palette: TokenlyPalette) {
        self.label = label
        self.value = value
        self.palette = palette
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(palette.mutedText)

            Spacer(minLength: 4)

            Text(value)
                .fontWeight(.medium)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}
