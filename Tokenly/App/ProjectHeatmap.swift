import Charts
import SwiftUI

struct ProjectHeatmap: View {
    let days: [Date: UsageTotals]
    var showsTrend = true
    let today: Date
    let range: OverviewRange
    var selectedDay: Binding<Date?>? = nil
    var workspaceTint = TokenlyPalette.green
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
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
        let count = range == .allTime ? 84 : range.dayCount
        let dates = (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let maximum = dates.compactMap { days[$0]?.knownTokens }.max() ?? 0
        let offset = dates.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let buckets = showsTrend ? trend(calendar: calendar) : []
        let start = range == .allTime ? days.keys.min() ?? today : dates.first ?? today

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Activity heatmap")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if let selectedDay {
                        Text(selectedDay.wrappedValue.map { "Filtering sessions recorded on " + $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + " · Click again to clear" }
                             ?? "Click any day bar to filter sessions below")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                }
                Spacer()
                HStack(spacing: 6) {
                    Text("Fewer").font(.system(size: 11)).foregroundStyle(TokenlyPalette.textSecondary)
                    HStack(spacing: 3) {
                        ForEach([0.15, 0.38, 0.65, 0.95], id: \.self) { alpha in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(workspaceTint.opacity(alpha))
                                .frame(width: 10, height: 10)
                        }
                    }
                    Text("More tokens").font(.system(size: 11)).foregroundStyle(TokenlyPalette.textSecondary)
                }
            }
            if dates.count <= 7 {
                TokenlyCardGrid(minimumColumnWidth: 76, maximumColumns: max(dates.count, 1), spacing: 8) {
                    ForEach(dates, id: \.self) { day in
                        if let selectedDay {
                            let active = selectedDay.wrappedValue == day
                            Button { selectedDay.wrappedValue = active ? nil : day } label: {
                                dayTile(day, maximum: maximum, active: active)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        } else {
                            dayTile(day, maximum: maximum, active: false)
                                .accessibilityElement(children: .combine)
                        }
                    }
                }
            } else {
                let weeks = (dates.count + offset + 6) / 7
                VStack(alignment: .leading, spacing: 14) {
                    Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                        ForEach(0..<7, id: \.self) { weekday in
                            GridRow {
                                Text(calendar.shortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + weekday) % 7])
                                    .font(.caption2).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                ForEach(0..<weeks, id: \.self) { week in
                                    let index = week * 7 + weekday - offset
                                    if dates.indices.contains(index) {
                                        let day = dates[index]
                                        if let selectedDay {
                                            let active = selectedDay.wrappedValue == day
                                            Button { selectedDay.wrappedValue = active ? nil : day } label: {
                                                cell(for: day, maximum: maximum)
                                                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(active ? workspaceTint : .clear) }
                                            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                                                .frame(maxWidth: 24)
                                        } else {
                                            cell(for: day, maximum: maximum).frame(maxWidth: 24)
                                        }
                                    } else { Color.clear.frame(maxWidth: 24, minHeight: 15, maxHeight: 15) }
                                }
                            }
                        }
                    }
                    HStack(spacing: 18) {
                        Label("\(dates.count { days[$0] != nil }) active days", systemImage: "calendar")
                        if let peak = dates.first(where: { days[$0]?.knownTokens == maximum }), maximum > 0 {
                            Label("Peak \(peak.formatted(.dateTime.month(.abbreviated).day())) · \(numbers.compact(maximum)) tokens",
                                  systemImage: "chart.bar.xaxis")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(TokenlyPalette.textSecondary)
                }
            }
            if !buckets.isEmpty, let first = calendar.dateInterval(of: grouping.unit, for: start)?.start,
               let last = calendar.dateInterval(of: grouping.unit, for: today)?.end {
                Divider().padding(.vertical, 3)
                TokenlyHeader {
                    Text("Usage by period")
                        .font(.system(size: 14.5, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                } actions: {
                    TokenlySegmentedControl(options: Grouping.allCases, selection: $grouping,
                                            title: "Group usage by", height: 34, label: \.rawValue)
                }
                Chart(buckets) { bucket in
                    BarMark(x: .value("Period", bucket.day, unit: grouping.unit), y: .value("Recorded tokens", bucket.tokens))
                        .foregroundStyle(workspaceTint.gradient)
                        .cornerRadius(3)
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
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine(stroke: StrokeStyle(dash: [3, 4])).foregroundStyle(TokenlyPalette.border)
                        if let count = value.as(Int64.self) {
                            AxisValueLabel {
                                Text(numbers.compact(count))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(TokenlyPalette.textSecondary)
                            }
                        }
                    }
                }
                .frame(height: 150)
            }
        }
    }

    private func dayTile(_ day: Date, maximum: Int64, active: Bool) -> some View {
        let usage = days[day]
        let tokens = usage?.knownTokens
        let ratio = maximum > 0 ? Double(tokens ?? 0) / Double(maximum) : 0
        let display = tokens.map(numbers.compact) ?? (usage == nil ? "0" : "—")
        return VStack(alignment: .leading, spacing: 7) {
            Text(day, format: .dateTime.weekday(.abbreviated).day())
                .font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
            Capsule()
                .fill(TokenlyPalette.track)
                .overlay {
                    Capsule().fill(workspaceTint).tokenlyBarFill(ratio)
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            Text(display)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(TokenlyPalette.textPrimary)
                .accessibilityLabel(tokens.map(numbers.exact) ?? (usage == nil ? "No recorded activity" : "Token count unavailable"))
        }
        .padding(8)
        .background(active ? workspaceTint.opacity(0.12) : TokenlyPalette.surfaceMuted, in: RoundedRectangle(cornerRadius: 8))
    }

    private func cell(for day: Date, maximum: Int64) -> some View {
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
            .fill(intensity > 0 ? workspaceTint.opacity(0.18 + 0.82 * intensity.squareRoot()) : .secondary.opacity(0.12))
            .overlay {
                if usage != nil && count == nil {
                    Image(systemName: "minus").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(height: selectedDay != nil && range.dayCount <= 7 ? 22 : 15)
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
