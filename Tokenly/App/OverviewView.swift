import SwiftUI
import Charts

struct OverviewView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
    @Bindable var store: TokenlyStore

    @State private var chartStyle: ChartStyleMode = .area
    @State private var measure: OverviewMeasure = .tokens
    @State private var hiddenAgents: Set<TokenlyAgentId> = []

    @State private var chartHistory: (range: TokenlyRange, buckets: [Date: [ProviderID: UsageTotals]])?
    @State private var chartReadFailed = false

    private struct ChartQuery: Equatable {
        let range: TokenlyRange
        let calendar: Calendar
        let today: Date
        let revision: Int
    }

    private struct HistoryPoint: Identifiable {
        let date: Date
        let totals: [ProviderID: UsageTotals]
        var id: String { String(date.timeIntervalSinceReferenceDate) }
    }

    private var visibleAgents: [TokenlyAgentId] {
        TokenlyAgentId.allCases.filter { agent in
            (store.agentFilter == nil || store.agentFilter == agent) && !hiddenAgents.contains(agent)
        }
    }

    private var chartQuery: ChartQuery {
        let calendar = Calendar.current
        return ChartQuery(range: store.range, calendar: calendar, today: calendar.startOfDay(for: .now),
                          revision: store.projectModel?.financeRevision ?? 0)
    }

    private func loadChart(_ query: ChartQuery) async {
        chartReadFailed = false
        let start = rangeStart(query)
        do {
            let repository = try await SQLiteUsageRepository.open()
            let usage = try await repository.workspaceAnalytics(provider: nil, starting: start, through: .now,
                                                               hourly: query.range == .today, calendar: query.calendar)
            try Task.checkCancellation()
            chartHistory = (query.range, usage.history)
        } catch {
            if !Task.isCancelled { chartReadFailed = true }
        }
    }

    private func rangeStart(_ query: ChartQuery) -> Date? {
        switch query.range {
        case .today: query.today
        case .sevenDays: query.calendar.date(byAdding: .day, value: -6, to: query.today)
        case .thirtyDays: query.calendar.date(byAdding: .day, value: -29, to: query.today)
        case .all: nil
        }
    }

    private func historyPoints(_ query: ChartQuery) -> [HistoryPoint] {
        guard let chartHistory, chartHistory.range == query.range,
              let start = rangeStart(query) ?? chartHistory.buckets.keys.min() else { return [] }
        let unit: Calendar.Component = switch query.range {
        case .today: .hour
        case .sevenDays, .thirtyDays: .day
        case .all: .month
        }
        var date = start
        var points: [HistoryPoint] = []
        let now = Date.now
        while date <= now {
            points.append(HistoryPoint(date: date, totals: chartHistory.buckets[date] ?? [:]))
            guard let next = query.calendar.date(byAdding: unit, value: 1, to: date), next > date else { break }
            date = next
        }
        return points
    }

    private struct FilteredPoint {
        let visibleTotalM: Double
        let visibleCostUsd: Double
        let visibleResponses: Int
    }

    private struct OverviewStats {
        let totalM: Double
        let inputM: Double
        let outputM: Double
        let freshInputM: Double
        let cacheReadsM: Double
        let reasoningK: Double
        let responses: Int
        let pricedResponses: Int
        let estApiUsd: Double
        let sessionsCount: Int
        let activeProjects: Int
        let inputShare: Double
        let outputShare: Double
        let cacheShare: Double
    }

    private var filteredSeries: [FilteredPoint] {
        let raw = TokenlySampleData.series(for: store.range)
        return raw.map { pt in
            let codexRaw = (store.agentFilter == nil || store.agentFilter == .codex) ? pt.codexM : 0
            let agRaw = (store.agentFilter == nil || store.agentFilter == .antigravity) ? pt.antigravityM : 0
            let ccRaw = (store.agentFilter == nil || store.agentFilter == .claudeCode) ? pt.claudeCodeM : 0
            let gemRaw = (store.agentFilter == nil || store.agentFilter == .geminiCli) ? pt.geminiCliM : 0

            let totalFiltered = codexRaw + agRaw + ccRaw + gemRaw
            let ratio = pt.totalM > 0 ? totalFiltered / pt.totalM : 0

            let codex = hiddenAgents.contains(.codex) ? 0 : codexRaw
            let ag = hiddenAgents.contains(.antigravity) ? 0 : agRaw
            let cc = hiddenAgents.contains(.claudeCode) ? 0 : ccRaw
            let gem = hiddenAgents.contains(.geminiCli) ? 0 : gemRaw

            return FilteredPoint(
                visibleTotalM: codex + ag + cc + gem,
                visibleCostUsd: (pt.estCostUsd * ratio * 100).rounded() / 100,
                visibleResponses: Int((Double(pt.responses) * ratio).rounded())
            )
        }
    }

    private var stats: OverviewStats {
        let sumTotalM = filteredSeries.reduce(0) { $0 + $1.visibleTotalM }
        let sumResponses = filteredSeries.reduce(0) { $0 + $1.visibleResponses }
        let sumCostUsd = filteredSeries.reduce(0) { $0 + $1.visibleCostUsd }

        let isExact7dAll = store.range == .sevenDays
            && store.agentFilter == nil
            && !hiddenAgents.contains(.codex)
            && !hiddenAgents.contains(.antigravity)

        let isExactToday = store.range == .today
            && store.agentFilter == nil
            && !hiddenAgents.contains(.codex)
            && !hiddenAgents.contains(.antigravity)

        let totalM: Double = {
            if isExact7dAll { return 542.77 }
            if isExactToday { return 292.54 }
            return sumTotalM
        }()
        let outputM: Double = {
            if isExact7dAll { return 1.85 }
            if isExactToday { return 0.70455 }
            return (totalM * 0.0034 * 100).rounded() / 100
        }()
        let inputM: Double = {
            if isExact7dAll { return 540.92 }
            if isExactToday { return 291.83 }
            return max(0, ((totalM - outputM) * 100).rounded() / 100)
        }()
        let freshInputM: Double = {
            if isExact7dAll { return 12.45 }
            if isExactToday { return 4.38 }
            return (inputM * 0.023 * 100).rounded() / 100
        }()
        let cacheReadsM: Double = {
            if isExact7dAll { return 528.47 }
            if isExactToday { return 287.45 }
            return max(0, ((inputM - freshInputM) * 100).rounded() / 100)
        }()
        let reasoningK: Double = {
            if isExact7dAll { return 161.63 }
            if isExactToday { return 159.93 }
            return (outputM * 87.3 * 100).rounded() / 100
        }()
        let responses: Int = {
            if isExact7dAll { return 3147 }
            if isExactToday { return 1397 }
            return sumResponses
        }()
        let pricedResponses: Int = {
            if isExact7dAll { return 3125 }
            if isExactToday { return 1391 }
            return max(0, Int((Double(responses) * 0.993).rounded()))
        }()
        let estApiUsd: Double = {
            if isExact7dAll { return 84.9001 }
            if isExactToday { return 32.9500 }
            return sumCostUsd
        }()

        let sessionsCount: Int = switch store.range {
        case .today: 3
        case .sevenDays: store.agentFilter == .codex ? 2 : (store.agentFilter == .antigravity ? 7 : 9)
        case .thirtyDays: 24
        case .all: 58
        }

        let activeProjects: Int = switch store.range {
        case .today: 1
        case .sevenDays: store.agentFilter == .codex ? 1 : (store.agentFilter == .antigravity ? 2 : 3)
        case .thirtyDays: 6
        case .all: 7
        }

        let inputShare = totalM > 0 ? (inputM / totalM) * 100 : 0
        let outputShare = totalM > 0 ? (outputM / totalM) * 100 : 0
        let cacheShare = inputM > 0 ? (cacheReadsM / inputM) * 100 : 0

        return OverviewStats(
            totalM: totalM,
            inputM: inputM,
            outputM: outputM,
            freshInputM: freshInputM,
            cacheReadsM: cacheReadsM,
            reasoningK: reasoningK,
            responses: responses,
            pricedResponses: pricedResponses,
            estApiUsd: estApiUsd,
            sessionsCount: sessionsCount,
            activeProjects: activeProjects,
            inputShare: inputShare,
            outputShare: outputShare,
            cacheShare: cacheShare
        )
    }

    var body: some View {
        let query = chartQuery
        VStack(alignment: .leading, spacing: 24) {
            headerControls
            kpiLedgerStrip
            heroSplitSection
            midSplitSection
            bottomSplitSection
        }
        .task(id: query) { await loadChart(query) }
    }

    // MARK: - Header & Controls

    private var headerControls: some View {
        TokenlyHeader {
            VStack(alignment: .leading, spacing: 4) {
                Text("Usage overview")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text(periodSubtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }
        } actions: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { agentMenu; rangePicker }.fixedSize()
                VStack(alignment: .leading, spacing: 8) { agentMenu; rangePicker }
            }
        }
    }

    private var agentMenu: some View { TokenlyAgentMenuPicker(selection: $store.agentFilter) }
    private var rangePicker: some View { RangeSegmentedPicker(selection: $store.range) }

    private var periodSubtitle: String {
        let query = chartQuery
        if query.range == .today {
            return query.today.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        }
        let start = rangeStart(query) ?? (chartHistory?.range == query.range ? chartHistory?.buckets.keys.min() : nil)
        guard let start, start < query.today else { return query.range.label }
        return (start..<query.today).formatted(.interval.day().month(.abbreviated).year())
    }

    // MARK: - 4-Column Hairline KPI Ledger

    private var kpiLedgerStrip: some View {
        TokenlyCardGrid(minimumColumnWidth: 185, maximumColumns: 4, spacing: 1) {
            kpiCell(
                title: "Input tokens",
                trailingText: "\(String(format: "%.1f", stats.inputShare))% share",
                trailingColor: TokenlyPalette.green,
                value: TokenlyFormat.volume(stats.inputM),
                subtitle: "\(String(format: "%.1f", stats.cacheShare))% served from prompt cache"
            )
            kpiCell(
                title: "Output tokens",
                trailingText: "\(String(format: "%.1f", stats.outputShare))% share",
                trailingColor: TokenlyPalette.indigo,
                value: TokenlyFormat.volume(stats.outputM),
                subtitle: "Includes \(String(format: "%.2f", stats.reasoningK))K reasoning tokens"
            )
            kpiActionCell(
                title: "Responses",
                actionLabel: "Inspect log",
                action: { store.activePage = .activity },
                value: stats.responses.formatted(),
                subtitle: "\(stats.sessionsCount) identified sessions · \(stats.pricedResponses.formatted()) priced"
            )
            kpiActionCell(
                title: "Active projects",
                actionLabel: "Directory",
                action: { store.activePage = .projects },
                value: "\(stats.activeProjects)",
                subtitle: store.range == .today
                    ? "With attributed usage · 0 unassigned"
                    : "With attributed usage · 253.76M unassigned"
            )
        }
        .background(TokenlyPalette.divider)
        .tokenlySurface()
    }

    private func kpiCell(
        title: String,
        trailingText: String,
        trailingColor: Color,
        value: String,
        subtitle: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                Spacer()
                Text(trailingText)
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(trailingColor)
            }
            Text(value).tokenlyMetricTransition(value)
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(TokenlyPalette.textPrimary)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)
                .lineLimit(2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TokenlyPalette.surface)
    }

    private func kpiActionCell(
        title: String,
        actionLabel: String,
        action: @escaping () -> Void,
        value: String,
        subtitle: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                Spacer()
                Button(actionLabel, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(TokenlyPalette.blue)
            }
            Text(value).tokenlyMetricTransition(value)
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(TokenlyPalette.textPrimary)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)
                .lineLimit(2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TokenlyPalette.surface)
    }

    // MARK: - Hero Split: Unified Chart + Agent Mix Donut

    private var heroSplitSection: some View {
        let points = historyPoints(chartQuery)
        let agents = visibleAgents
        let slices = agentSlices(in: points, agents: agents)
        let total = slices.compactMap(\.value).reduce(0, +)
        let coverage = measurementCoverage(in: points, agents: agents)
        let headline = slices.contains { $0.value != nil }
            ? formattedMeasure(total, partial: coverage.reported < coverage.requests)
            : "Unavailable"
        return TokenlyCardGrid(minimumColumnWidth: 320, spacing: 24, firstColumnShare: 0.69) {
            VStack(alignment: .leading, spacing: 16) {
                TokenlyHeader {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(headline).tokenlyMetricTransition(headline)
                                .font(.system(size: 24, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text(measure.label)
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        Text(chartStyle == .bar ? "Click an agent to show or hide its series" : "Total for the visible agents")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                } actions: {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { measureMenu; chartStylePicker }.fixedSize()
                        VStack(alignment: .leading, spacing: 8) { measureMenu; chartStylePicker }
                    }
                }

                Divider().overlay(TokenlyPalette.divider)

                chartLegend

                if chartReadFailed {
                    chartMessage("Couldn’t read recorded usage")
                } else if chartHistory?.range != store.range {
                    ProgressView("Loading recorded usage…").frame(maxWidth: .infinity, minHeight: 260)
                } else if !slices.contains(where: { $0.value != nil }) {
                    chartMessage(agents.isEmpty ? "Select an agent to show usage" : "No recorded values for this measure")
                } else {
                    historyChart(points: points, agents: agents)
                }
            }
            .tokenlyCard(fillRow: true)

            // Right: Agent Mix Donut
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Agent mix")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text(agentMixSubtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    Button("Quotas") {
                        store.activePage = .providers
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.green)
                }

                Divider().overlay(TokenlyPalette.divider)

                ZStack {
                    if total == 0 {
                        Circle()
                            .stroke(TokenlyPalette.track, lineWidth: 26)
                            .frame(width: 138, height: 138)
                    } else {
                        Chart(slices.filter { ($0.value ?? 0) > 0 }) { slice in
                            SectorMark(
                                angle: .value("Share", slice.value ?? 0),
                                innerRadius: .ratio(0.68),
                                angularInset: 2
                            )
                            .foregroundStyle(slice.agentId.tint(for: colorScheme))
                        }
                        .frame(width: 164, height: 164)
                    }

                    VStack(spacing: 2) {
                        let count = String(slices.count { ($0.value ?? 0) > 0 })
                        Text(count).tokenlyMetricTransition(count)
                            .font(.system(size: 24, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("active agents")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
                .frame(height: 164)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: slices.map(\.value))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)

                VStack(spacing: 0) {
                    ForEach(slices) { row in
                        Button {
                            store.agentFilter = (store.agentFilter == row.agentId) ? nil : row.agentId
                            hiddenAgents.remove(row.agentId)
                        } label: {
                            HStack {
                                HStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(row.agentId.tint(for: colorScheme))
                                        .frame(width: 10, height: 10)
                                    Text(row.agentId.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                }
                                Spacer()
                                let share = row.value.map { total > 0 ? ($0 / total).formatted(.percent.precision(.fractionLength(0...1))) : "0%" }
                                Text(share ?? "—")
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(TokenlyPalette.textSecondary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if row.agentId != .geminiCli {
                            Divider().overlay(TokenlyPalette.divider)
                        }
                    }
                }

                Spacer(minLength: 0)

                Divider().overlay(TokenlyPalette.divider)

                HStack {
                    Text("Click an agent row to filter workspace")
                        .font(.system(size: 11.5))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                    Spacer()
                    if store.agentFilter != nil {
                        Button("Reset") { store.agentFilter = nil }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.green)
                    }
                }
            }
            .tokenlyCard(fillRow: true)
        }
    }

    private var measureMenu: some View { TokenlyMeasureMenuPicker(selection: $measure) }

    private var chartStylePicker: some View {
        HStack(spacing: 2) {
            ForEach(ChartStyleMode.allCases) { mode in
                Button {
                    chartStyle = mode
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode == .area ? "chart.xyaxis.line" : "chart.bar.fill")
                            .font(.system(size: 11))
                        Text(mode.label)
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(chartStyle == mode ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(chartStyle == mode ? TokenlyPalette.segmentedActive : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chartStyle == mode ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: 28)
        .background(TokenlyPalette.segmentedBg)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
        )
        .fixedSize()
    }

    private var chartLegend: some View {
        TokenlyCardGrid(minimumColumnWidth: 108, maximumColumns: 4, spacing: 6) {
            ForEach(TokenlyAgentId.allCases) { agent in
                let hidden = hiddenAgents.contains(agent)
                Button { toggleAgent(agent) } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(agent.tint(for: colorScheme)).frame(width: 10, height: 10)
                        Text(agent.displayName).font(.system(size: 12, weight: .medium)).strikethrough(hidden)
                    }
                    .foregroundStyle(hidden ? TokenlyPalette.textMuted : TokenlyPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(hidden ? "Hidden" : "Shown")
            }
        }
    }

    // MARK: - Mid Split: Project Usage + Token Composition

    private var midSplitSection: some View {
        TokenlyCardGrid(minimumColumnWidth: 324, spacing: 24, firstColumnShare: nil) {
            // Project Usage
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Project usage")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Attributed workspace volume vs unassigned sessions")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    Button("View all") { store.activePage = .projects }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TokenlyPalette.blue)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)

                Divider().overlay(TokenlyPalette.divider)

                VStack(spacing: 16) {
                    if attributedProjectRows.isEmpty && unassignedProjectRow == nil {
                        VStack(spacing: 6) {
                            Text("No project activity for this filter")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            Text("Try changing the agent filter or date range")
                                .font(.system(size: 11.5))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(attributedProjectRows, id: \.name) { row in
                            Button {
                                store.inspectProjectActivity(row.name)
                            } label: {
                                VStack(spacing: 8) {
                                    HStack {
                                        HStack(spacing: 6) {
                                            Text(row.name)
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(TokenlyPalette.textPrimary)
                                            Text("· \(row.agentId.displayName)")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(TokenlyPalette.textMuted)
                                        }
                                        Spacer()
                                        HStack(spacing: 4) {
                                            Text(TokenlyFormat.volume(row.tokensM))
                                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                                .monospacedDigit()
                                                .foregroundStyle(TokenlyPalette.textPrimary)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(TokenlyPalette.textMuted)
                                        }
                                    }
                                    HairlineProgressBar(
                                        progress: (row.tokensM / max(maxProjectM, 1)) * 100,
                                        color: row.agentId.tint(for: colorScheme),
                                        height: 6
                                    )
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if let unassigned = unassignedProjectRow {
                            Divider().overlay(TokenlyPalette.divider)
                            Button {
                                store.inspectProjectActivity("Unassigned")
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Unassigned activity")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(TokenlyPalette.textSecondary)
                                        Text("Sessions without workspace directory attribution")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(TokenlyPalette.textMuted)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Text(TokenlyFormat.volume(unassigned.tokensM))
                                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                            .monospacedDigit()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    .foregroundStyle(TokenlyPalette.amber)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(20)
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tokenlySurface()

            // Token Composition
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Token composition")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Fresh input, cache reads, cache writes, output, and reasoning")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    Text("Partial counts")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(TokenlyPalette.amber)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)

                Divider().overlay(TokenlyPalette.divider)

                VStack(spacing: 16) {
                    // Proportional bar
                    TokenlyCompositionBar(segments: [
                        .init(amount: stats.freshInputM, color: TokenlyPalette.blue),
                        .init(amount: stats.cacheReadsM, color: TokenlyPalette.green),
                        .init(amount: stats.outputM, color: TokenlyPalette.indigo)
                    ])

                    VStack(spacing: 0) {
                        compositionRow("Fresh input", value: TokenlyFormat.volume(stats.freshInputM), color: TokenlyPalette.blue)
                        Divider().overlay(TokenlyPalette.divider)
                        compositionRow("Cache reads", value: TokenlyFormat.volume(stats.cacheReadsM), color: TokenlyPalette.green)
                        Divider().overlay(TokenlyPalette.divider)
                        compositionRow("Cache writes", value: "0", color: TokenlyPalette.amber)
                        Divider().overlay(TokenlyPalette.divider)
                        compositionRow("Output", value: TokenlyFormat.volume(stats.outputM), color: TokenlyPalette.indigo)
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    VStack(spacing: 6) {
                        HStack {
                            Text("Cache share of recorded input")
                                .font(.system(size: 12.5))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            Spacer()
                            Text("\(String(format: "%.1f", stats.cacheShare))%")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.green)
                        }
                        HStack {
                            Text("Reasoning within output")
                                .font(.system(size: 12.5))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            Spacer()
                            Text("\(String(format: "%.2f", stats.reasoningK))K")
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(20)
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tokenlySurface()
        }
    }

    // MARK: - Bottom Split: Model Usage + Estimated API Value & Quotas

    private var bottomSplitSection: some View {
        TokenlyCardGrid(minimumColumnWidth: 430, spacing: 24, firstColumnShare: 0.61) {
            // Top Models Table
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Model usage")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text(store.agentFilter == nil
                            ? "Highest-volume models across Codex and Antigravity"
                            : "Highest-volume models for \(store.agentFilter!.displayName)")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    Button {
                        store.activePage = .models
                    } label: {
                        HStack(spacing: 4) {
                            Text("Compare models")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TokenlyPalette.blue)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)

                Divider().overlay(TokenlyPalette.divider)

                VStack(spacing: 0) {
                    // Header
                    HStack {
                        Text("Model").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Agent").frame(width: 104, alignment: .leading)
                        Text("Cached").frame(width: 64, alignment: .trailing)
                        Text("Tokens").frame(width: 82, alignment: .trailing)
                        Text("Est. API Value").frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textMuted)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)

                    Divider().overlay(TokenlyPalette.divider)

                    let visibleModels = store.agentFilter == nil
                        ? Array(store.models.prefix(5))
                        : store.models.filter { $0.agentId == store.agentFilter }

                    if visibleModels.isEmpty {
                        VStack(spacing: 6) {
                            Text("No model usage recorded for this filter")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            Text("Try selecting a different agent or timeframe")
                                .font(.system(size: 11.5))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        ForEach(visibleModels) { model in
                            Button {
                                store.activePage = .models
                            } label: {
                                HStack {
                                    Text(model.model)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    AgentSwatchLabel(agentId: model.agentId, fontSize: 12)
                                        .frame(width: 104, alignment: .leading)

                                    Text("\(String(format: "%.1f", model.cachedInputPct))%")
                                        .font(.system(size: 12, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(TokenlyPalette.textSecondary)
                                        .frame(width: 64, alignment: .trailing)

                                    Text(TokenlyFormat.volume(model.tokensM))
                                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                        .frame(width: 82, alignment: .trailing)

                                    Text(TokenlyFormat.usd(model.estApiValueUsd))
                                        .font(.system(size: 12, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(TokenlyPalette.textSecondary)
                                        .frame(width: 96, alignment: .trailing)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider().overlay(TokenlyPalette.divider)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .tokenlyScrollableColumns(minWidth: 518)
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tokenlySurface()

            // Estimated API-Equivalent Value & Live Provider Windows
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Estimated API-equivalent value")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Spacer()
                    Button("Finances") { store.activePage = .finances }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TokenlyPalette.blue)
                }

                Divider().overlay(TokenlyPalette.divider)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("$\(String(format: "%.4f", stats.estApiUsd))")
                            .font(.system(size: 26, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("USD (partial)")
                            .font(.system(size: 13))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }

                    HStack {
                        Text("\(stats.pricedResponses.formatted()) of \(stats.responses.formatted()) responses priced")
                        Spacer()
                        Text("Recorded charges: Unavailable")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                }

                Divider().overlay(TokenlyPalette.divider)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Live Provider Windows")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Spacer()
                        Button("All windows") { store.activePage = .providers }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.green)
                    }

                    ForEach(store.providers.filter { $0.primaryWindow != nil }) { provider in
                        if let primary = provider.primaryWindow {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("\(provider.name) · \(primary.label)")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(primary.remainingPct.formatted(.number.precision(.fractionLength(0...1))))% left")
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                }
                                HairlineProgressBar(
                                    progress: primary.remainingPct,
                                    color: provider.id.tint(for: colorScheme),
                                    height: 5
                                )
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .tokenlyCard(fillRow: true)
        }
    }

    // MARK: - Helpers

    private var chartPrimaryColor: Color {
        if let agent = store.agentFilter {
            return agent.tint(for: colorScheme)
        }
        let visibleAgents = TokenlyAgentId.allCases.filter { !hiddenAgents.contains($0) }
        if visibleAgents.count == 1, let sole = visibleAgents.first {
            return sole.tint(for: colorScheme)
        }
        return TokenlyPalette.green
    }

    private func chartMessage(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(TokenlyPalette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 260)
    }

    private func historyChart(points: [HistoryPoint], agents: [TokenlyAgentId]) -> some View {
        let labels = Dictionary(uniqueKeysWithValues: points.map { ($0.id, chartDateLabel($0.date)) })
        let step = max(1, (points.count + 7) / 8)
        let ticks = points.enumerated().compactMap { $0.offset.isMultiple(of: step) ? $0.element.id : nil }
        return Chart {
            ForEach(points) { point in
                if chartStyle == .area {
                    let values = agents.compactMap { measuredValue(point.totals[$0.providerID]) }
                    if point.totals.isEmpty || !values.isEmpty {
                        let total = values.reduce(0, +)
                        AreaMark(x: .value("Date", point.id), y: .value(measure.label, total))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(
                                colors: [chartPrimaryColor.opacity(0.24), chartPrimaryColor.opacity(0.01)],
                                startPoint: .top, endPoint: .bottom
                            ))
                        LineMark(x: .value("Date", point.id), y: .value(measure.label, total))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .foregroundStyle(chartPrimaryColor)
                    }
                } else {
                    ForEach(agents) { agent in
                        if let value = measuredValue(point.totals[agent.providerID]) {
                            BarMark(x: .value("Date", point.id), y: .value(measure.label, value), stacking: .standard)
                                .foregroundStyle(agent.tint(for: colorScheme))
                                .cornerRadius(3)
                                .accessibilityLabel("\(agent.displayName), \(chartDateLabel(point.date))")
                                .accessibilityValue(formattedMeasure(value))
                        }
                    }
                }
            }
        }
        .chartXScale(domain: points.map(\.id))
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .foregroundStyle(TokenlyPalette.divider)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(formattedMeasure(number))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisValueLabel {
                    if let key = value.as(String.self), let label = labels[key] {
                        Text(label)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
            }
        }
        .frame(height: 260)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: measure)
    }

    private func chartDateLabel(_ date: Date) -> String {
        switch store.range {
        case .today: date.formatted(.dateTime.hour())
        case .sevenDays: date.formatted(.dateTime.weekday(.abbreviated))
        case .thirtyDays: date.formatted(.dateTime.month(.abbreviated).day())
        case .all: date.formatted(.dateTime.month(.abbreviated).year())
        }
    }

    private func measuredValue(_ totals: UsageTotals?) -> Double? {
        guard let totals else { return nil }
        switch measure {
        case .tokens: return totals.knownTokens.map(Double.init)
        case .cost: return totals.estimatedCosts["USD"].map { NSDecimalNumber(decimal: $0.amount).doubleValue }
        case .responses: return Double(totals.requestCount)
        }
    }

    private func measurementCoverage(in points: [HistoryPoint], agents: [TokenlyAgentId]) -> (reported: Int, requests: Int) {
        guard measure == .cost else { return (0, 0) }
        var coverage = (reported: 0, requests: 0)
        for point in points {
            for agent in agents {
                guard let totals = point.totals[agent.providerID] else { continue }
                coverage.reported += totals.estimatedCosts["USD"]?.recordedRequests ?? 0
                coverage.requests += totals.requestCount
            }
        }
        return coverage
    }

    private func formattedMeasure(_ value: Double, partial: Bool = false) -> String {
        switch measure {
        case .tokens: return numbers.compactQuantity(value)
        case .cost: return TokenlyFormat.usd(value, isPartial: partial)
        case .responses: return value.formatted(.number.precision(.fractionLength(0)))
        }
    }

    private var agentMixSubtitle: String {
        switch measure {
        case .tokens: "Share of recorded tokens by agent"
        case .cost: "Share of estimated API value by agent"
        case .responses: "Share of recorded responses by agent"
        }
    }

    private func toggleAgent(_ agent: TokenlyAgentId) {
        if hiddenAgents.contains(agent) {
            hiddenAgents.remove(agent)
        } else if hiddenAgents.count < TokenlyAgentId.allCases.count - 1 {
            hiddenAgents.insert(agent)
        }
    }

    private struct DonutSlice: Identifiable {
        var id: TokenlyAgentId { agentId }
        let agentId: TokenlyAgentId
        let value: Double?
    }

    private func agentSlices(in points: [HistoryPoint], agents: [TokenlyAgentId]) -> [DonutSlice] {
        TokenlyAgentId.allCases.map { agent in
            let values = agents.contains(agent) ? points.compactMap { measuredValue($0.totals[agent.providerID]) } : []
            return DonutSlice(agentId: agent, value: values.isEmpty ? nil : values.reduce(0, +))
        }
    }

    private struct ProjectUsageRow {
        let name: String
        let agentId: TokenlyAgentId
        let tokensM: Double
        let unassigned: Bool
    }

    private var projectUsageRows: [ProjectUsageRow] {
        let scale: Double = switch store.range {
        case .today: 0.985
        case .sevenDays: 1.0
        case .thirtyDays: 1.45
        case .all: 1.7
        }
        let base: [ProjectUsageRow] = [
            ProjectUsageRow(name: "Tokenly", agentId: .codex, tokensM: 266.43, unassigned: false),
            ProjectUsageRow(name: "CrossFade", agentId: .antigravity, tokensM: store.range == .today ? 0 : 13.72 * (store.range == .sevenDays ? 1 : 3.57), unassigned: false),
            ProjectUsageRow(name: "bilkuanmol.live", agentId: .antigravity, tokensM: store.range == .today ? 0 : 8.86 * (store.range == .sevenDays ? 1 : 3.95), unassigned: false),
            ProjectUsageRow(name: "Unassigned activity", agentId: .antigravity, tokensM: store.range == .today ? 0 : 253.76 * (store.range == .sevenDays ? 1 : scale), unassigned: true)
        ]
        return base.filter { row in
            (store.agentFilter == nil || store.agentFilter == row.agentId) && row.tokensM > 0
        }
    }

    private var attributedProjectRows: [ProjectUsageRow] {
        projectUsageRows.filter { !$0.unassigned }
    }

    private var unassignedProjectRow: ProjectUsageRow? {
        projectUsageRows.first { $0.unassigned }
    }

    private var maxProjectM: Double {
        projectUsageRows.map(\.tokensM).max() ?? 1
    }

    private func compositionRow(_ label: String, value: String, color: Color) -> some View {
        HStack {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 10, height: 10)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textPrimary)
            }
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(TokenlyPalette.textPrimary)
        }
        .padding(.vertical, 8)
    }
}
