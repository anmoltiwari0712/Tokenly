import SwiftUI
import Charts

struct OverviewView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    @State private var chartStyle: ChartStyleMode = .area
    @State private var measure: OverviewMeasure = .tokens
    @State private var hiddenAgents: Set<TokenlyAgentId> = []

    private struct FilteredPoint: Identifiable {
        let id: String
        let xLabel: String
        let codexM: Double
        let antigravityM: Double
        let claudeCodeM: Double
        let geminiCliM: Double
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
        let codexPct: Double
        let agPct: Double
        let gemPct: Double
        let activeAgentCount: Int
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
                id: pt.id,
                xLabel: store.range == .sevenDays ? pt.dayShort : pt.dateLabel,
                codexM: codex,
                antigravityM: ag,
                claudeCodeM: cc,
                geminiCliM: gem,
                visibleTotalM: codex + ag + cc + gem,
                visibleCostUsd: (pt.estCostUsd * ratio * 100).rounded() / 100,
                visibleResponses: Int((Double(pt.responses) * ratio).rounded())
            )
        }
    }

    private var stats: OverviewStats {
        let sumTotalM = filteredSeries.reduce(0) { $0 + $1.visibleTotalM }
        let sumCodexM = filteredSeries.reduce(0) { $0 + $1.codexM }
        let sumAgM = filteredSeries.reduce(0) { $0 + $1.antigravityM }
        let sumGemM = filteredSeries.reduce(0) { $0 + $1.geminiCliM }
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

        let mixTotal = max(sumCodexM + sumAgM + sumGemM, 0.0001)
        let codexPct: Double = {
            if isExact7dAll { return 49.1 }
            if isExactToday { return 94.9 }
            return (sumCodexM / mixTotal) * 100
        }()
        let agPct: Double = {
            if isExact7dAll { return 50.9 }
            if isExactToday { return 5.1 }
            return (sumAgM / mixTotal) * 100
        }()
        let gemPct = isExact7dAll ? 0 : (sumGemM / mixTotal) * 100
        let activeAgentCount = [sumCodexM, sumAgM, sumGemM].filter { $0 > 0 }.count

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
            cacheShare: cacheShare,
            codexPct: codexPct,
            agPct: agPct,
            gemPct: gemPct,
            activeAgentCount: activeAgentCount
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            headerControls
            kpiLedgerStrip
            heroSplitSection
            midSplitSection
            bottomSplitSection
        }
    }

    // MARK: - Header & Controls

    private var headerControls: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Usage overview")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text(store.range.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            Spacer()

            HStack(spacing: 10) {
                TokenlyAgentMenuPicker(selection: $store.agentFilter)

                RangeSegmentedPicker(selection: $store.range)
            }
        }
    }

    // MARK: - 4-Column Hairline KPI Ledger

    private var kpiLedgerStrip: some View {
        HStack(spacing: 0) {
            kpiCell(
                title: "Input tokens",
                trailingText: "\(String(format: "%.1f", stats.inputShare))% share",
                trailingColor: TokenlyPalette.green,
                value: TokenlyFormat.volume(stats.inputM),
                subtitle: "\(String(format: "%.1f", stats.cacheShare))% served from prompt cache"
            )
            Divider().overlay(TokenlyPalette.divider)
            kpiCell(
                title: "Output tokens",
                trailingText: "\(String(format: "%.1f", stats.outputShare))% share",
                trailingColor: TokenlyPalette.indigo,
                value: TokenlyFormat.volume(stats.outputM),
                subtitle: "Includes \(String(format: "%.2f", stats.reasoningK))K reasoning tokens"
            )
            Divider().overlay(TokenlyPalette.divider)
            kpiActionCell(
                title: "Responses",
                actionLabel: "Inspect log",
                action: { store.activePage = .activity },
                value: stats.responses.formatted(),
                subtitle: "\(stats.sessionsCount) identified sessions · \(stats.pricedResponses.formatted()) priced"
            )
            Divider().overlay(TokenlyPalette.divider)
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
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(TokenlyPalette.textPrimary)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)
                .lineLimit(1)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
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
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(TokenlyPalette.textPrimary)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)
                .lineLimit(1)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Hero Split: Unified Chart + Agent Mix Donut

    private var heroSplitSection: some View {
        HStack(alignment: .top, spacing: 24) {
            // Left: Unified Recorded Tokens & Agent Comparison Chart
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(heroHeadlineValue)
                                .font(.system(size: 24, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text(measure.label)
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        Text(store.range == .today
                            ? "Daily trajectory & agent split · Standardized M scale"
                            : "Daily trajectory & agent split · Standardized M scale (click legend to isolate)")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }

                    Spacer()

                    HStack(alignment: .center, spacing: 8) {
                        TokenlyMeasureMenuPicker(selection: $measure)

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
                                }
                                .buttonStyle(.plain)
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
                    }
                }

                Divider().overlay(TokenlyPalette.divider)

                // Clickable Agent Legend
                HStack {
                    HStack(spacing: 16) {
                        ForEach(TokenlyAgentId.allCases) { agent in
                            let isHidden = hiddenAgents.contains(agent)
                            Button {
                                toggleAgent(agent)
                            } label: {
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(agent.tint(for: colorScheme))
                                        .frame(width: 10, height: 10)
                                    Text(agent.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .strikethrough(isHidden)
                                        .foregroundStyle(isHidden ? TokenlyPalette.textMuted : TokenlyPalette.textPrimary)
                                }
                                .opacity(isHidden ? 0.4 : 1.0)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    Text(store.range == .sevenDays ? "20–26 Nov" : (store.range == .today ? "26 Nov" : store.range.label))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(TokenlyPalette.textMuted)
                }

                // Swift Charts Trajectory / Stacked Bar
                Chart {
                    if chartStyle == .area || measure != .tokens {
                        ForEach(filteredSeries) { pt in
                            let yVal = measure == .tokens
                                ? pt.visibleTotalM
                                : (measure == .cost ? pt.visibleCostUsd : Double(pt.visibleResponses))

                            AreaMark(
                                x: .value("Date", pt.xLabel),
                                y: .value("Value", yVal)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [chartPrimaryColor.opacity(0.24), chartPrimaryColor.opacity(0.01)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            LineMark(
                                x: .value("Date", pt.xLabel),
                                y: .value("Value", yVal)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .foregroundStyle(chartPrimaryColor)
                        }
                    } else {
                        ForEach(filteredSeries) { pt in
                            if pt.antigravityM > 0 {
                                BarMark(
                                    x: .value("Date", pt.xLabel),
                                    y: .value("Tokens", pt.antigravityM)
                                )
                                .foregroundStyle(TokenlyAgentId.antigravity.tint(for: colorScheme))
                                .cornerRadius(3)
                            }
                            if pt.codexM > 0 {
                                BarMark(
                                    x: .value("Date", pt.xLabel),
                                    y: .value("Tokens", pt.codexM)
                                )
                                .foregroundStyle(TokenlyAgentId.codex.tint(for: colorScheme))
                                .cornerRadius(3)
                            }
                            if pt.geminiCliM > 0 {
                                BarMark(
                                    x: .value("Date", pt.xLabel),
                                    y: .value("Tokens", pt.geminiCliM)
                                )
                                .foregroundStyle(TokenlyAgentId.geminiCli.tint(for: colorScheme))
                                .cornerRadius(3)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { val in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                            .foregroundStyle(TokenlyPalette.divider)
                        AxisValueLabel {
                            if let num = val.as(Double.self) {
                                Text(formatYAxis(num))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(TokenlyPalette.textMuted)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: 260)
            }
            .tokenlyCard()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right: Agent Mix Donut
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Agent mix")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Share of recorded tokens by coding agent")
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
                    if donutSlices.isEmpty {
                        Circle()
                            .stroke(TokenlyPalette.track, lineWidth: 26)
                            .frame(width: 138, height: 138)
                    } else {
                        Chart(donutSlices) { slice in
                            SectorMark(
                                angle: .value("Share", slice.value),
                                innerRadius: .ratio(0.68),
                                angularInset: 2
                            )
                            .foregroundStyle(slice.agentId.tint(for: colorScheme))
                        }
                        .frame(width: 164, height: 164)
                    }

                    VStack(spacing: 2) {
                        Text("\(stats.activeAgentCount)")
                            .font(.system(size: 24, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("active agents")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)

                VStack(spacing: 0) {
                    ForEach(agentBreakdownRows, id: \.agentId) { row in
                        Button {
                            store.agentFilter = (store.agentFilter == row.agentId) ? nil : row.agentId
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
                                Text(row.pct > 0 ? "\(String(format: "%.1f", row.pct))%" : "—")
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
            .tokenlyCard()
            .frame(width: 340)
            .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Mid Split: Project Usage + Token Composition

    private var midSplitSection: some View {
        HStack(alignment: .top, spacing: 24) {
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
            .tokenlySurface()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                    GeometryReader { geo in
                        let denom = stats.totalM
                        if denom > 0 {
                            let freshW = max(stats.freshInputM > 0 ? 8 : 0, geo.size.width * CGFloat(stats.freshInputM / denom))
                            let outputW = max(stats.outputM > 0 ? 6 : 0, geo.size.width * CGFloat(stats.outputM / denom))
                            let cacheW = max(0, geo.size.width - freshW - outputW - (stats.freshInputM > 0 && stats.outputM > 0 ? 4 : 0))
                            HStack(spacing: 2) {
                                if stats.freshInputM > 0 { Rectangle().fill(TokenlyPalette.blue).frame(width: freshW) }
                                if stats.cacheReadsM > 0 { Rectangle().fill(TokenlyPalette.green).frame(width: cacheW) }
                                if stats.outputM > 0 { Rectangle().fill(TokenlyPalette.indigo).frame(width: outputW) }
                            }
                            .clipShape(Capsule())
                        } else {
                            Capsule().fill(TokenlyPalette.track)
                        }
                    }
                    .frame(height: 10)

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
            .tokenlySurface()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Bottom Split: Model Usage + Estimated API Value & Quotas

    private var bottomSplitSection: some View {
        HStack(alignment: .top, spacing: 24) {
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
                .frame(maxHeight: .infinity)
            }
            .tokenlySurface()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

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
            .tokenlyCard()
            .frame(width: 440)
            .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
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

    private var heroHeadlineValue: String {
        switch measure {
        case .tokens: return TokenlyFormat.volume(stats.totalM)
        case .cost: return TokenlyFormat.usd(stats.estApiUsd, isPartial: true)
        case .responses: return "\(stats.responses.formatted()) resp"
        }
    }

    private func formatYAxis(_ val: Double) -> String {
        switch measure {
        case .cost: return "$\(Int(val))"
        case .responses: return val >= 1000 ? String(format: "%.1fk", val / 1000) : "\(Int(val))"
        case .tokens: return "\(Int(val))M"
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
        let value: Double
    }

    private var donutSlices: [DonutSlice] {
        [
            DonutSlice(agentId: .codex, value: stats.codexPct),
            DonutSlice(agentId: .antigravity, value: stats.agPct),
            DonutSlice(agentId: .claudeCode, value: 0),
            DonutSlice(agentId: .geminiCli, value: stats.gemPct)
        ].filter { $0.value > 0 }
    }

    private var agentBreakdownRows: [(agentId: TokenlyAgentId, pct: Double)] {
        [
            (.antigravity, stats.agPct),
            (.codex, stats.codexPct),
            (.claudeCode, 0),
            (.geminiCli, stats.gemPct)
        ]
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
