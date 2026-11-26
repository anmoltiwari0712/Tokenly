import Charts
import SwiftUI

struct OverviewUsageChart: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    @FocusState private var chartFocused: Bool
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
    @State private var selectedDate: Date?

    @AppStorage("usageChartBars") private var bars = false

    let range: OverviewRange
    let buckets: [OverviewBucket]
    let dateLabel: String
    let total: Int?
    var measure: Binding<TrendMeasure>? = nil
    var embedded = false

    enum TrendMeasure: String, CaseIterable {
        case tokens = "Recorded tokens"
        case input = "Input tokens"
        case output = "Output tokens"
        case responses = "Responses"

        func count(in totals: UsageTotals) -> Int64? {
            switch self {
            case .tokens: totals.knownTokens
            case .input: totals.knownInputTokens
            case .output: totals.output.value
            case .responses: Int64(totals.requestCount)
            }
        }
    }

    private var unit: String { measure?.wrappedValue == .responses ? "responses" : "tokens" }
    private var palette: TokenlyPalette { TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard) }
    private func reading(_ bucket: OverviewBucket) -> String {
        bucket.available ? "\(numbers.exact(Int64(bucket.tokens))) " + unit : "Unavailable"
    }

    var body: some View {
        let selected = selectedBucket

        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    headline.fixedSize()
                    Spacer(minLength: 4)
                    chartControls
                }
                VStack(alignment: .leading, spacing: 8) {
                    headline
                    chartControls
                }
            }
            Divider()
            HStack(spacing: 12) {
                HStack(spacing: 14) {
                    ForEach(ProviderID.allCases, id: \.self) { agent in
                        HStack(spacing: 5) {
                            DashboardSwatch(color: palette.tint(for: agent), size: 9)
                            Text(agent.quotaName)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.mutedText)
                        }
                    }
                }
                Spacer(minLength: 6)
                if let selected {
                    Text(bucketLabel(selected) + " · " + reading(selected))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .fontWeight(.medium)
                } else {
                    Text(dateLabel)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.mutedText)
                }
            }
            usageChart(palette: palette, selected: selected).frame(height: 250)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(embedded ? 0 : 16)
        .modifier(OptionalChartSurface(embedded: embedded))
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(total.map { numbers.compact(Int64($0)) } ?? "Unavailable")
                    .help(total.map { numbers.exact(Int64($0)) + " " + unit } ?? "Unavailable")
                    .accessibilityLabel(total.map { numbers.exact(Int64($0)) + " " + unit } ?? "Unavailable")
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.primaryText)
                    .monospacedDigit()
                Text(measure?.wrappedValue.rawValue ?? "Recorded tokens")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.mutedText)
            }
            Text("Daily trajectory & agent split · Standardized M scale")
                .font(.system(size: 12))
                .foregroundStyle(palette.mutedText)
        }
    }

    private var chartControls: some View {
        HStack(spacing: 8) {
            if let measure {
                DashboardMenu(title: "Chart metric", value: measure.wrappedValue.rawValue, symbol: "chart.xyaxis.line") {
                    Picker("Chart metric", selection: measure) {
                        ForEach(TrendMeasure.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.inline)
                }
            }
            Picker("Chart style", selection: $bars) {
                Label("Trend", systemImage: "chart.xyaxis.line").tag(false)
                Label("Agent Split", systemImage: "chart.bar.fill").tag(true)
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }

    private struct OptionalChartSurface: ViewModifier {
        let embedded: Bool

        func body(content: Content) -> some View {
            if embedded { content }
            else { content.dashboardSurface() }
        }
    }

    private var selectedBucket: OverviewBucket? {
        guard let selectedDate else { return nil }
        return buckets.first { $0.start <= selectedDate && selectedDate < $0.end }
    }

    private var axisBuckets: [OverviewBucket] {
        let interval: Int
        switch range {
        case .today: interval = 4
        case .week: interval = 1
        case .month: interval = 5
        case .allTime: interval = max(1, (buckets.count + 4) / 5)
        }
        return buckets.filter { $0.id.isMultiple(of: interval) }
    }

    private func usageChart(palette: TokenlyPalette, selected: OverviewBucket?) -> some View {
        let start = buckets.first?.start ?? Date.distantPast
        let end = buckets.last?.end ?? start.addingTimeInterval(3600)

        let drawable = buckets.filter(\.available)
        let hasMissing = buckets.count != drawable.count
        return Chart {
            if let selected {
                RuleMark(x: .value("Period", selected.midpoint))
                    .foregroundStyle(palette.accent.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
            }

            ForEach(drawable) { bucket in
                let inset = bucket.end.timeIntervalSince(bucket.start) * 0.16
                if bars || hasMissing {
                    RectangleMark(xStart: .value("Start", bucket.start.addingTimeInterval(inset)),
                                  xEnd: .value("End", bucket.end.addingTimeInterval(-inset)),
                                  yStart: .value("Baseline", 0), yEnd: .value("Tokens", bucket.tokens))
                        .cornerRadius(3)
                        .foregroundStyle(palette.accent.opacity(selected == nil || selected?.id == bucket.id ? 0.95 : 0.4))
                        .accessibilityLabel(Text(bucketLabel(bucket)))
                        .accessibilityValue(Text(reading(bucket)))
                } else {
                    AreaMark(x: .value("Period", bucket.midpoint), y: .value("Tokens", bucket.tokens))
                        .interpolationMethod(.linear)
                        .foregroundStyle(LinearGradient(colors: [palette.accent.opacity(0.24), palette.accent.opacity(0.015)], startPoint: .top, endPoint: .bottom))
                        .accessibilityHidden(true)
                    LineMark(x: .value("Period", bucket.midpoint), y: .value("Tokens", bucket.tokens))
                        .interpolationMethod(.linear).lineStyle(StrokeStyle(lineWidth: 2.6))
                        .foregroundStyle(palette.accent)
                        .accessibilityLabel(Text(bucketLabel(bucket)))
                        .accessibilityValue(Text(reading(bucket)))
                    if buckets.count == 1 || selected?.id == bucket.id {
                        PointMark(x: .value("Period", bucket.midpoint), y: .value("Tokens", bucket.tokens))
                            .foregroundStyle(palette.primaryText).accessibilityHidden(true)
                    }
                }
            }
        }
        .chartXScale(domain: start...end, range: .plotDimension(padding: 8))
        .chartXAxis {
            AxisMarks(values: axisBuckets.map(\.midpoint)) { value in
                if let date = value.as(Date.self), let bucket = axisBuckets.first(where: { $0.midpoint == date }) {
                    AxisValueLabel(centered: false, anchor: .center) {
                        Text(axisLabel(bucket))
                            .font(.caption2)
                            .foregroundStyle(palette.mutedText)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
                    .foregroundStyle(palette.mutedText.opacity(0.23))
                if let tokens = value.as(Int.self) {
                    AxisValueLabel {
                        Text(numbers.compact(Int64(tokens)))
                            .font(.caption2)
                            .foregroundStyle(palette.mutedText)
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard let frame = proxy.plotFrame else { return }
                        let plot = geometry[frame]
                        if case .active(let point) = phase, plot.contains(point) {
                            selectedDate = proxy.value(atX: point.x - plot.minX)
                        } else if !chartFocused {
                            selectedDate = nil
                        }
                    }
                    .gesture(SpatialTapGesture().onEnded { event in
                        guard let plotFrame = proxy.plotFrame else { return }
                        let plot = geometry[plotFrame]
                        guard plot.contains(event.location) else { return }

                        selectedDate = proxy.value(atX: event.location.x - plot.minX)
                        chartFocused = true
                    })
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel((measure?.wrappedValue.rawValue ?? "Demo tokens") + " by period")
        .focusable()
        .focused($chartFocused)
        .onMoveCommand(perform: moveSelection)
        .onExitCommand { selectedDate = nil }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        guard !buckets.isEmpty else { return }
        let index = selectedBucket.flatMap { selected in buckets.firstIndex { $0.id == selected.id } }
        switch direction {
        case .left:
            selectedDate = buckets[index.map { max(0, $0 - 1) } ?? buckets.count - 1].midpoint
        case .right:
            selectedDate = buckets[index.map { min(buckets.count - 1, $0 + 1) } ?? 0].midpoint
        default:
            break
        }
    }

    private func axisLabel(_ bucket: OverviewBucket) -> String {
        switch range {
        case .today: bucket.start.formatted(.dateTime.hour())
        case .week: bucket.start.formatted(.dateTime.weekday(.abbreviated))
        case .month, .allTime: bucket.start.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private func bucketLabel(_ bucket: OverviewBucket) -> String {
        if range == .today {
            return bucket.start.formatted(.dateTime.hour().minute())
        }
        if range == .allTime, let lastDay = calendar.date(byAdding: .day, value: -1, to: bucket.end) {
            return (bucket.start..<lastDay)
                .formatted(.interval.year().month(.abbreviated).day())
        }
        return bucket.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
