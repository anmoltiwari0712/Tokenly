import Charts
import SwiftUI

struct OverviewUsageChart: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var chartFocused: Bool
    @State private var selectedDate: Date?

    let range: OverviewRange
    let buckets: [OverviewDemoData.Bucket]
    let dateLabel: String
    let total: Int

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let selected = selectedBucket

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Token usage")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(total.formatted())
                            .font(.system(size: 28, weight: .semibold))
                            .monospacedDigit()
                        Text("tokens")
                            .font(.callout)
                            .foregroundStyle(palette.mutedText)
                    }
                    .accessibilityElement(children: .combine)
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(selected.map(bucketLabel) ?? dateLabel)
                        .foregroundStyle(palette.mutedText)

                    if let selected {
                        Text("\(selected.tokens.formatted()) tokens")
                            .fontWeight(.medium)
                            .monospacedDigit()
                    }
                }
                .font(.callout)
                .multilineTextAlignment(.trailing)
                .accessibilityElement(children: .combine)
            }

            usageChart(palette: palette, selected: selected)
                .frame(height: 176)
        }
        .padding(16)
        .background(palette.secondarySurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.primary.opacity(0.08))
                .allowsHitTesting(false)
        }
    }

    private var selectedBucket: OverviewDemoData.Bucket? {
        guard let selectedDate else { return nil }
        return buckets.first { $0.start <= selectedDate && selectedDate < $0.end }
    }

    private var axisBuckets: [OverviewDemoData.Bucket] {
        let interval: Int
        switch range {
        case .today: interval = 4
        case .week: interval = 1
        case .month: interval = 5
        case .allTime: interval = 3
        }
        return buckets.filter { $0.id.isMultiple(of: interval) }
    }

    private func usageChart(palette: TokenlyPalette, selected: OverviewDemoData.Bucket?) -> some View {
        let start = buckets.first?.start ?? Date.distantPast
        let end = buckets.last?.end ?? start.addingTimeInterval(3600)

        return Chart {
            if let selected {
                RuleMark(x: .value("Period", selected.midpoint))
                    .foregroundStyle(palette.accent.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
            }

            ForEach(buckets) { bucket in
                let inset = bucket.end.timeIntervalSince(bucket.start) * 0.16
                RectangleMark(
                    xStart: .value("Start", bucket.start.addingTimeInterval(inset)),
                    xEnd: .value("End", bucket.end.addingTimeInterval(-inset)),
                    yStart: .value("Baseline", 0),
                    yEnd: .value("Tokens", bucket.tokens)
                )
                .cornerRadius(3)
                .foregroundStyle(palette.accent.opacity(selected == nil || selected?.id == bucket.id ? 0.9 : 0.35))
                .accessibilityLabel(Text(bucketLabel(bucket)))
                .accessibilityValue(Text("\(bucket.tokens.formatted()) tokens"))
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
                AxisGridLine()
                    .foregroundStyle(palette.mutedText.opacity(0.23))
                if let tokens = value.as(Int.self) {
                    AxisValueLabel {
                        Text(tokens.formatted(.number.notation(.compactName)))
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
        .accessibilityLabel("Tokens by period")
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

    private func axisLabel(_ bucket: OverviewDemoData.Bucket) -> String {
        switch range {
        case .today: bucket.start.formatted(.dateTime.hour())
        case .week: bucket.start.formatted(.dateTime.weekday(.abbreviated))
        case .month, .allTime: bucket.start.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private func bucketLabel(_ bucket: OverviewDemoData.Bucket) -> String {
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
