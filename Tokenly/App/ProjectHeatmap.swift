import Charts
import SwiftUI

struct ProjectHeatmap: View {
    @Environment(\.colorScheme) private var colorScheme
    let days: [Date: UsageTotals]
    var showsTrend = true
    let today: Date
    let range: OverviewRange
    @State private var grouping: Grouping = .day

    private enum Grouping: String, CaseIterable, Identifiable {
        case day = "Day"
        case week = "Week"
        case month = "Month"

        var id: Self { self }
        var unit: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            }
        }
    }

    var body: some View {
        let calendar = Calendar.current
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let count = range == .allTime ? 84 : range.dayCount
        let dates = (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let maximum = dates.compactMap { days[$0]?.knownTokens }.max() ?? 0
        let offset = dates.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let labels = calendar.veryShortStandaloneWeekdaySymbols
        let buckets = showsTrend ? trend(calendar: calendar) : []
        let start = range == .allTime ? days.keys.min() ?? today : dates.first ?? today

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Activity heatmap").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if range == .allTime { Text("Last 12 weeks").font(.caption).foregroundStyle(.secondary) }
            }
            Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                GridRow {
                    ForEach(0..<7, id: \.self) { offset in
                        Text(labels[(calendar.firstWeekday - 1 + offset) % 7])
                            .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(0..<((dates.count + offset + 6) / 7), id: \.self) { week in
                    GridRow {
                        ForEach(0..<7, id: \.self) { day in
                            let index = week * 7 + day - offset
                            if dates.indices.contains(index) {
                                cell(for: dates[index], maximum: maximum, palette: palette)
                            } else {
                                Color.clear.frame(height: 15).accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(palette.accent.opacity(0.18)).frame(width: 10, height: 10)
                RoundedRectangle(cornerRadius: 2).fill(palette.accent.opacity(0.55)).frame(width: 10, height: 10)
                RoundedRectangle(cornerRadius: 2).fill(palette.accent).frame(width: 10, height: 10)
                Text("Fewer to more recorded tokens").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }.accessibilityHidden(true)

            if !buckets.isEmpty, let first = calendar.dateInterval(of: grouping.unit, for: start)?.start,
               let last = calendar.dateInterval(of: grouping.unit, for: today)?.end {
                Divider().padding(.vertical, 3)
                HStack {
                    Text("Usage by period").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Picker("Group by", selection: $grouping) {
                        ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel("Group usage by")
                }
                Chart(buckets) { bucket in
                    BarMark(x: .value("Period", bucket.day, unit: grouping.unit), y: .value("Recorded tokens", bucket.tokens))
                        .foregroundStyle(palette.accent)
                        .accessibilityLabel(bucket.day.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue("\(bucket.tokens.formatted()) recorded tokens")
                }
                .chartXScale(domain: first...last)
                .chartXAxis {
                    AxisMarks(values: axisDates(from: first, to: last, calendar: calendar)) { _ in
                        AxisGridLine()
                        AxisTick()
                        if grouping == .month {
                            AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits))
                        } else {
                            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                .frame(height: 130)
            }
        }
    }

    private func cell(for day: Date, maximum: Int64, palette: TokenlyPalette) -> some View {
        let usage = days[day]
        let count = usage?.knownTokens
        let intensity = count.map { maximum > 0 ? Double($0) / Double(maximum) : 0 } ?? 0
        let value = if let count {
            "\(count.formatted()) recorded tokens"
        } else {
            usage == nil ? "No recorded activity" : "Token count unavailable"
        }
        let detail = "\(day.formatted(date: .abbreviated, time: .omitted)) · \(value)"
        return RoundedRectangle(cornerRadius: 3)
            .fill(intensity > 0 ? palette.accent.opacity(0.18 + 0.82 * intensity.squareRoot()) : .secondary.opacity(0.12))
            .overlay {
                if usage != nil && count == nil {
                    Image(systemName: "minus").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(height: 15)
            .help(detail)
            .accessibilityLabel(detail)
    }

    private struct Bucket: Identifiable {
        let day: Date
        let tokens: Int64
        var id: Date { day }
    }

    private func trend(calendar: Calendar) -> [Bucket] {
        var grouped: [Date: Int64] = [:]
        for (day, usage) in days {
            guard let total = usage.knownTokens,
                  let start = calendar.dateInterval(of: grouping.unit, for: day)?.start else { continue }
            // These nonnegative subtotals already fit within the checked project total.
            grouped[start, default: 0] += total
        }
        return grouped.sorted(by: { $0.key < $1.key }).map { Bucket(day: $0.key, tokens: $0.value) }
    }

    private func axisDates(from start: Date, to end: Date, calendar: Calendar) -> [Date] {
        let unit = grouping.unit
        let count = calendar.dateComponents([unit], from: start, to: end).value(for: unit) ?? 1
        let step = max(1, (count + 4) / 5)
        return stride(from: 0, to: count, by: step).compactMap { calendar.date(byAdding: unit, value: $0, to: start) }
    }
}
