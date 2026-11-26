import Charts
import SwiftUI

struct ProjectHeatmap: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    let days: [Date: UsageTotals]
    var showsTrend = true
    let today: Date
    let range: OverviewRange
    var selectedDay: Binding<Date?>? = nil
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
        let palette = TokenlyPalette(colorScheme: colorScheme, referenceDashboard: referenceDashboard)
        let count = range == .allTime ? 84 : range.dayCount
        let dates = (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let maximum = dates.compactMap { days[$0]?.knownTokens }.max() ?? 0
        let offset = dates.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let buckets = showsTrend ? trend(calendar: calendar) : []
        let start = range == .allTime ? days.keys.min() ?? today : dates.first ?? today

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Activity heatmap").font(.headline).accessibilityAddTraits(.isHeader)
                    if let selectedDay {
                        Text(selectedDay.wrappedValue.map { "Sessions last active " + $0.formatted(date: .abbreviated, time: .omitted) }
                             ?? "Choose a day to filter by last session activity.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if selectedDay?.wrappedValue != nil {
                    Button("Clear day") { selectedDay?.wrappedValue = nil }.buttonStyle(.link)
                }
                if range == .allTime, selectedDay?.wrappedValue == nil {
                    Text("Last 12 weeks").font(.caption).foregroundStyle(.secondary)
                }
            }
            if dates.count <= 7 {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(dates, id: \.self) { day in
                        let dayTile = VStack(alignment: .leading, spacing: 6) {
                            Text(day, format: .dateTime.weekday(.abbreviated)).foregroundStyle(.secondary)
                            cell(for: day, maximum: maximum, palette: palette)
                            let tokens = days[day]?.knownTokens
                            Text(tokens.map(numbers.compact) ?? (days[day] == nil ? "0" : "—")).monospacedDigit()
                        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                        if let selectedDay {
                            let active = selectedDay.wrappedValue == day
                            Button { selectedDay.wrappedValue = active ? nil : day } label: {
                                dayTile.padding(6)
                                    .background(palette.elevatedSurface.opacity(active ? 1 : 0.5),
                                                in: RoundedRectangle(cornerRadius: 6))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6).strokeBorder(active ? palette.accent : palette.border)
                                    }
                            }.buttonStyle(.plain).accessibilityElement(children: .combine)
                                .accessibilityAddTraits(active ? .isSelected : [])
                        } else {
                            dayTile
                        }
                    }
                }
            } else {
                let weeks = (dates.count + offset + 6) / 7
                HStack(alignment: .top, spacing: 22) {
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
                                                cell(for: day, maximum: maximum, palette: palette)
                                                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(active ? palette.accent : .clear) }
                                            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                                                .frame(maxWidth: 24)
                                        } else {
                                            cell(for: day, maximum: maximum, palette: palette).frame(maxWidth: 24)
                                        }
                                    } else { Color.clear.frame(maxWidth: 24, minHeight: 15, maxHeight: 15) }
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Active days").font(.caption).foregroundStyle(.secondary)
                        Text(dates.filter { days[$0] != nil }.count.formatted()).font(.title2.weight(.semibold)).monospacedDigit()
                        if let peak = dates.first(where: { days[$0]?.knownTokens == maximum }), maximum > 0 {
                            Text("Peak day").font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                            Text(peak, format: .dateTime.month(.abbreviated).day()).font(.headline)
                            Text(numbers.compact(maximum) + " tokens").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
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
