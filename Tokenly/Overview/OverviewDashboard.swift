import SwiftUI

struct OverviewDashboard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var range: OverviewRange
    @Bindable var usage: UsageOverviewModel
    private let demo = OverviewDemoData()

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let summary = demo.summary(for: range)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                controls(palette: palette)

                if usage.source != .demo {
                    recordedUsage(palette: palette)
                } else {
                    demoUsage(summary, palette: palette)
                }
                importDetails(palette: palette)
            }
            .frame(maxWidth: 1080)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .task { await usage.load() }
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

    @ViewBuilder
    private func recordedUsage(palette: TokenlyPalette) -> some View {
        if let period = usage.overview?.periods[range], period.requests > 0 {
            OverviewUsageChart(range: range, buckets: period.buckets, dateLabel: period.dateLabel, total: period.tokens)
                .id(range)

            if period.hasIncompleteUsage {
                Text("Some cache counts are unavailable. Totals include the counts that were recorded.")
                    .font(.caption)
                    .foregroundStyle(palette.mutedText)
            }

            tokenTotals(palette: palette)
            Divider()
            metricColumns {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Activity").font(.headline).accessibilityAddTraits(.isHeader)
                    OverviewMetric("Recorded responses", period.requests.formatted(), palette: palette)
                    OverviewMetric("Active projects", period.projects.formatted(), palette: palette)
                    OverviewMetric("Most-used model", period.topModel ?? "Unavailable", palette: palette)
                    OverviewMetric("Most-active project", period.topProject ?? "Unavailable", palette: palette)
                }
            } costs: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Costs and credits").font(.headline).accessibilityAddTraits(.isHeader)
                    OverviewMetric("Estimated API-equivalent value", "Unavailable", palette: palette)
                    OverviewMetric("Actual API spending", "Unavailable", palette: palette)
                    OverviewMetric("Available API credits", "Unavailable", palette: palette)
                }
            }
        } else {
            ContentUnavailableView(
                "No recorded \(usage.source.rawValue) usage", systemImage: "chart.bar.xaxis",
                description: Text(usage.overview?.hasRecords == true
                                  ? "Choose a wider date range." : "Choose this provider in Import usage to read local transcripts.")
            )
            if usage.overview?.hasRecords == true { tokenTotals(palette: palette) }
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

    @ViewBuilder
    private func importDetails(palette: TokenlyPalette) -> some View {
        if let message = usage.message {
            Text(message).font(.callout).foregroundStyle(palette.mutedText)
        }
        if let report = usage.report, let provider = usage.importSource {
            DisclosureGroup("\(provider.rawValue) import · New responses \(report.inserted.formatted())") {
                VStack(alignment: .leading, spacing: 5) {
                    OverviewMetric("Transcripts checked", "\(report.filesChecked) of \(report.filesFound)", palette: palette)
                    OverviewMetric("Unchanged transcripts", report.unchangedFiles.formatted(), palette: palette)
                    OverviewMetric("Duplicate responses", report.duplicates.formatted(), palette: palette)
                    OverviewMetric("Skipped records", report.invalidRecords.formatted(), palette: palette)
                    OverviewMetric("Unsupported transcripts", report.unsupportedFiles.formatted(), palette: palette)
                    OverviewMetric("Unreadable locations", report.unreadableLocations.formatted(), palette: palette)
                    OverviewMetric("Transcripts with incomplete tails", report.incompleteFiles.formatted(), palette: palette)
                }
                .padding(.top, 6)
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

    private func controls(palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Usage source", selection: $usage.source) {
                    ForEach(UsageOverviewModel.Source.allCases, id: \.self) { source in
                        Text(source.rawValue).tag(source)
                    }
                }
                .fixedSize()
                Spacer()
                if usage.isImporting {
                    if let report = usage.report, report.filesFound > 0 {
                        ProgressView(value: Double(report.filesChecked), total: Double(report.filesFound))
                            .frame(width: 64)
                            .accessibilityLabel("Usage import progress")
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Button("Cancel Import") { usage.cancelImport() }
                } else {
                    Menu("Import usage", systemImage: "square.and.arrow.down") {
                        Button("Codex") { usage.startImport(.codex) }
                        Button("Claude Code") { usage.startImport(.claudeCode) }
                    }
                    .fixedSize()
                    .help("Read usage metadata from local coding sessions.")
                }
            }

            HStack(spacing: 12) {
                Label(usage.source == .demo ? "Demo data" : "Local \(usage.source.rawValue) usage",
                      systemImage: usage.source == .demo ? "flask" : "internaldrive")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(palette.mutedText)
                Spacer(minLength: 4)
                Picker("Date range", selection: $range) {
                    ForEach(OverviewRange.allCases) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }

    private func tokenTotals(palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(usage.source == .demo ? "Token totals" : "Recorded token totals")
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

                    Text(usage.source == .demo ? demo.summary(for: range).tokens.formatted()
                         : usage.overview?.periods[range]?.tokens.formatted() ?? "—")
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
