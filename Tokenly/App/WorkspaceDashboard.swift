import Charts
import SwiftUI

struct WorkspaceDashboard: View {
    let page: SidebarPage
    @Binding var range: OverviewRange
    @Bindable var usage: UsageOverviewModel
    let revision: Int
    let quotas: QuotaMonitor
    let openQuotas: (ProviderID) -> Void
    let openProject: (ProjectSelection) -> Void
    let navigate: (SidebarPage) -> Void

    private struct Filter: Equatable {
        let range: OverviewRange
        let source: UsageOverviewModel.Source
        let day: Date
        let calendar: Calendar
        let revision: Int
        let retry: Int
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
    @State private var loaded: (Filter, WorkspaceAnalytics)?
    @State private var failure: Filter?
    @State private var retry = 0
    @State private var search = ""
    @State private var showActiveProjects = false
    @State private var chartView: OverviewChartView = .trend
    @State private var trendMeasure: OverviewUsageChart.TrendMeasure = .tokens
    @State private var showsModelMatrix = false
    @State private var selectedDay: Date?
    @State private var selectedRow: ExplorerRow.ID?
    @State private var sortOrder: [KeyPathComparator<ExplorerRow>] = []
    private var palette: TokenlyPalette { TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard) }

    var body: some View {
        let calendar = Calendar.current
        let query = Filter(range: range, source: usage.source, day: calendar.startOfDay(for: .now),
                           calendar: calendar, revision: revision, retry: retry)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        DashboardHeading(title, subtitle).fixedSize()
                        Spacer(minLength: 20)
                        sourcePicker
                        rangePicker
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        DashboardHeading(title, subtitle)
                        ViewThatFits(in: .horizontal) {
                            HStack { sourcePicker; Spacer(); rangePicker }
                            VStack(alignment: .leading, spacing: 8) { sourcePicker; rangePicker }
                        }
                    }
                }
                if usage.source == .demo {
                    OverviewDashboard(range: $range)
                } else if let loaded, loaded.0 == query {
                    if page == .overview {
                        overview(loaded.1, filter: query)
                    } else {
                        explorer(loaded.1)
                    }
                } else if failure == query {
                    ContentUnavailableView {
                        Label("Couldn’t read recorded usage", systemImage: "externaldrive.badge.exclamationmark")
                    } actions: { Button("Try again") { retry += 1 } }
                } else {
                    ProgressView("Reading local history…").frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .background(palette.background)
        .inspector(isPresented: Binding(get: { selectedRow != nil }, set: { if !$0 { selectedRow = nil } })) {
            if let data = loaded?.1, let id = selectedRow, let row = explorerRows(data).first(where: { $0.id == id }) {
                inspector(row, data: data)
            }
        }
        .onChange(of: query.source) { selectedRow = nil }
        .onChange(of: range) { selectedRow = nil; selectedDay = nil }
        .onChange(of: selectedDay) { selectedRow = nil }
        .onChange(of: search) { selectedRow = nil }
        .task(id: query) {
            guard query.source != .demo else { return }
            let start = query.range == .allTime ? nil : calendar.date(byAdding: .day, value: 1 - query.range.dayCount, to: query.day)
            do {
                let store = try await SQLiteUsageRepository.open()
                let result = try await store.workspaceAnalytics(provider: query.source.providerID, starting: start,
                    through: .now, hourly: range == .today, calendar: calendar)
                try Task.checkCancellation()
                loaded = (query, result)
            } catch {
                if !Task.isCancelled { failure = query }
            }
        }
    }

    private var title: String {
        switch page {
        case .models: "Model usage"
        case .activity: "Session activity"
        default: "Usage overview"
        }
    }

    private var subtitle: String {
        switch page {
        case .models: "Compare recorded models, prompt cache reuse, and estimated API value across coding agents"
        case .activity: "Explore sessions by project, model, day, or coding agent"
        default:
            switch range {
            case .today:
                "Today · " + Date.now.formatted(.dateTime.day().month(.abbreviated).year())
            case .week:
                "Last 7 days · " + rangeSubtitle(7)
            case .month:
                "Last 30 days · " + rangeSubtitle(30)
            case .allTime:
                "All-time recorded activity"
            }
        }
    }

    private func rangeSubtitle(_ days: Int) -> String {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let start = calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today
        return (start..<today).formatted(.interval.day().month(.abbreviated).year())
    }

    private var sourcePicker: some View {
        DashboardMenu(title: "Filter by agent", value: usage.source == .demo ? "Demo data" : usage.source.rawValue,
                      symbol: usage.source.providerID?.quotaSymbol ?? "square.stack.3d.up") {
            Picker("Agent", selection: $usage.source) {
                Text("All agents").tag(UsageOverviewModel.Source.all)
                ForEach(UsageOverviewModel.Source.allCases.filter { $0.providerID != nil }, id: \.self) { source in
                    Label(source.rawValue, systemImage: source.providerID?.quotaSymbol ?? "terminal").tag(source)
                }
                if page == .overview { Divider(); Text("Demo data").tag(UsageOverviewModel.Source.demo) }
            }.pickerStyle(.inline)
        }
    }

    private var rangePicker: some View { DashboardPeriodControl(selection: $range) }

    private func overview(_ data: WorkspaceAnalytics, filter: Filter) -> some View {
        let totals = data.usage.totals
        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    kpis(data, firstPair: true)
                    Divider()
                    kpis(data, firstPair: false)
                }.frame(minWidth: 684).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    HStack(spacing: 0) { kpis(data, firstPair: true) }.fixedSize(horizontal: false, vertical: true)
                    Divider()
                    HStack(spacing: 0) { kpis(data, firstPair: false) }.fixedSize(horizontal: false, vertical: true)
                }
            }.dashboardSurface().accessibilityElement(children: .contain).accessibilityLabel("Usage counters")
            if totals.requestCount == 0 {
                emptyState
            } else {
                let chart = usageChart(data, filter: filter)
                let mix = agentSummary(data)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        chart.frame(maxWidth: .infinity, maxHeight: .infinity)
                        mix.frame(width: 285).frame(maxHeight: .infinity)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 14) { chart; mix }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        topProjects(data)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        accounting(data)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 14) { topProjects(data); accounting(data) }
                }
            }
            if totals.requestCount > 0 { modelAndValue(data) }
            if let period = usage.overview, usage.source.providerID != nil {
                DisclosureGroup("Recorded token totals by period") {
                    ForEach(OverviewRange.allCases) { range in
                        LabeledContent(range.rawValue, value: period.periods[range].map { numbers.exact(Int64($0.tokens)) } ?? "Unavailable")
                    }
                }.padding(16).dashboardSurface()
            }
        }
    }

    @ViewBuilder private func kpis(_ data: WorkspaceAnalytics, firstPair: Bool) -> some View {
        let totals = data.usage.totals
        let totalTokens = totals.knownTokens ?? 0
        let inputTokens = totals.knownInputTokens ?? 0
        let outputTokens = totals.output.value ?? 0
        let inputShare = totalTokens > 0 ? (Double(inputTokens) / Double(totalTokens)) * 100 : 0
        let outputShare = totalTokens > 0 ? (Double(outputTokens) / Double(totalTokens)) * 100 : 0
        let cached = totals.cachedInput.value ?? 0
        let cacheShare = inputTokens > 0 ? (Double(cached) / Double(inputTokens)) * 100 : 0
        let unassignedTokens = data.projects[.unassigned]?.totals.knownTokens

        if firstPair {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Text("Input tokens").font(.system(size: 12)).foregroundStyle(palette.mutedText)
                    Spacer(minLength: 0)
                    Text(String(format: "%.1f%% share", inputShare))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
                Text(compact(totals.knownInputTokens))
                    .font(.system(size: 26, weight: .semibold, design: .monospaced))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Text(String(format: "%.1f%% served from prompt cache", cacheShare))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.mutedText).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .padding(16).contentShape(Rectangle())

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Text("Output tokens").font(.system(size: 12)).foregroundStyle(palette.mutedText)
                    Spacer(minLength: 0)
                    Text(String(format: "%.1f%% share", outputShare))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.tint(for: .antigravity))
                }
                Text(compact(totals.output.value))
                    .font(.system(size: 26, weight: .semibold, design: .monospaced))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Text(totals.reasoning.value.map { "Includes " + compact($0) + " reasoning tokens" } ?? "Reasoning unavailable")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.mutedText).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .padding(16).contentShape(Rectangle())
        } else {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Text("Responses").font(.system(size: 12)).foregroundStyle(palette.mutedText)
                    Spacer(minLength: 0)
                    Button { navigate(.activity) } label: {
                        Text("Inspect log")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(red: 0x25/255.0, green: 0x63/255.0, blue: 0xEB/255.0))
                    }.buttonStyle(.plain)
                }
                Text(totals.requestCount.formatted())
                    .font(.system(size: 26, weight: .semibold, design: .monospaced))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Text("\(data.sessions.count.formatted()) identified sessions · \(totals.pricedRequests.formatted()) priced")
                    .font(.system(size: 12)).foregroundStyle(palette.mutedText).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .padding(16).contentShape(Rectangle())

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Text("Active projects").font(.system(size: 12)).foregroundStyle(palette.mutedText)
                    Spacer(minLength: 0)
                    Button { navigate(.projects) } label: {
                        Text("Directory")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(red: 0x25/255.0, green: 0x63/255.0, blue: 0xEB/255.0))
                    }.buttonStyle(.plain)
                }
                Text(data.projects.keys.filter { $0 != .unassigned }.count.formatted())
                    .font(.system(size: 26, weight: .semibold, design: .monospaced))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                HStack(spacing: 2) {
                    Text("With attributed usage · ")
                    Text(unassignedTokens.map { compact($0) + " unassigned" } ?? "0 unassigned")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.warning)
                }
                .font(.system(size: 12)).foregroundStyle(palette.mutedText).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .padding(16).contentShape(Rectangle())
        }
    }

    private func metric(_ title: String, _ value: String, accessory: String?, tint: Color, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(palette.mutedText)
                Spacer(minLength: 0)
                if let accessory {
                    Text(accessory).monospacedDigit().foregroundStyle(tint)
                }
            }.font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
            Text(value).font(.system(size: 26, weight: .semibold, design: .monospaced))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Text(detail).font(.caption).foregroundStyle(palette.mutedText).lineLimit(2)
        }.frame(maxWidth: .infinity, minHeight: 77, alignment: .topLeading)
            .padding(15).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private func percent(_ amount: Int64?, of total: Int64?) -> String? {
        guard let amount, let total, total > 0 else { return nil }
        return (Double(amount) / Double(total)).formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func cacheDetail(_ totals: UsageTotals) -> String {
        percent(totals.cachedInput.value, of: totals.knownInputTokens).map { $0 + " of recorded input cached" } ?? "Cache share unavailable"
    }

    private func usageChart(_ data: WorkspaceAnalytics, filter: Filter) -> some View {
        Group {
            if chartView == .trend {
                trend(data, filter: filter)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Usage history").font(.headline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        DashboardMenu(title: "Chart view", value: chartView.rawValue, symbol: "chart.bar.xaxis") {
                            Picker("Chart view", selection: $chartView) {
                                ForEach(OverviewChartView.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }.pickerStyle(.inline)
                        }
                    }
                    WorkspaceHistoryChart(data: data, range: range, measure: chartView)
                }
                .padding(16)
                .dashboardSurface()
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No recorded responses", systemImage: "waveform.path")
        } description: {
            Text("Try a longer period or check this agent’s import status.")
        } actions: {
            Button("Open provider settings") { navigate(.settings) }
        }
        .frame(maxWidth: .infinity).padding().dashboardSurface()
    }

    private func trend(_ data: WorkspaceAnalytics, filter: Filter) -> some View {
        let calendar = filter.calendar
        let start = range == .allTime ? calendar.startOfDay(for: data.first ?? filter.day)
            : calendar.date(byAdding: .day, value: 1 - range.dayCount, to: filter.day) ?? filter.day
        let end = calendar.date(byAdding: .day, value: 1, to: filter.day) ?? filter.day
        let dates = RecordedOverview.boundaries(from: start, to: end, range: range, calendar: calendar)
        var index = 0
        let values = data.buckets.sorted { $0.key < $1.key }
        let buckets = zip(dates, dates.dropFirst()).prefix { $0.0 <= Date.now }.enumerated().map { item in
            let (left, right) = item.element
            var tokens: Int64 = 0
            var hasRecords = false
            var hasCounts = false
            while index < values.count && values[index].key < right {
                hasRecords = true
                if let amount = trendMeasure.count(in: values[index].value) {
                    hasCounts = true
                    tokens += amount
                }
                index += 1
            }
            return OverviewBucket(id: item.offset, start: left, end: right, tokens: Int(tokens), available: !hasRecords || hasCounts)
        }
        let dateLabel = start == filter.day ? start.formatted(.dateTime.month(.abbreviated).day())
            : (start..<filter.day).formatted(.interval.month(.abbreviated).day())
        return OverviewUsageChart(range: range, buckets: buckets,
            dateLabel: dateLabel,
            total: trendMeasure.count(in: data.usage.totals).map(Int.init), measure: $trendMeasure, embedded: false).id(filter.range)
    }

    @ViewBuilder private func agentSummary(_ data: WorkspaceAnalytics) -> some View {
        if let provider = usage.source.providerID {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let quota = quotas.snapshot.quota(for: provider)
                let window = quota?.tightestWindow
                VStack(alignment: .leading, spacing: 12) {
                    HStack { AgentGlyph(provider: provider); Text("Current quota").font(.headline) }
                    if let quota, let window, let remaining = quota.remaining(for: window, at: context.date) {
                        Text(window.percentLabel).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("Remaining · " + window.title).font(.callout)
                        ProgressView(value: remaining, total: 100).progressViewStyle(.linear).tint(palette.tint(for: provider))
                        if let reset = window.resetsAt {
                            Text("Resets " + reset.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Label(quota?.status(for: window, at: context.date).rawValue ?? "Unavailable", systemImage: "clock")
                            .foregroundStyle(.secondary)
                    }
                    Button("View provider windows") { openQuotas(provider) }.buttonStyle(.link)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16).dashboardSurface()
            }
        } else {
            agentMix(data)
        }
    }

    private func agentMix(_ data: WorkspaceAnalytics) -> some View {
        let total = data.usage.totals.knownTokens ?? 0
        let agents = ProviderID.allCases
        let activeAgentCount = agents.filter { (data.agents[$0]?.totals.knownTokens ?? 0) > 0 }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Agent mix")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text("Share of recorded tokens by coding agent")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
                Spacer()
                Button {
                    navigate(.providers)
                } label: {
                    Text("Quotas")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.accent)
                }.buttonStyle(.plain)
            }
            Divider()
            if total > 0 {
                Chart(agents, id: \.self) { agent in
                    if let tokens = data.agents[agent]?.totals.knownTokens, tokens > 0 {
                        SectorMark(angle: .value("Recorded tokens", tokens), innerRadius: .ratio(0.68), angularInset: 1.5)
                            .foregroundStyle(palette.tint(for: agent))
                            .accessibilityLabel(agent.quotaName).accessibilityValue(numbers.exact(tokens))
                    }
                }
                .frame(height: 130)
                .overlay {
                    VStack(spacing: 2) {
                        Text(activeAgentCount.formatted())
                            .font(.system(size: 24, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.primaryText)
                        Text(activeAgentCount == 1 ? "active agent" : "active agents")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.mutedText)
                    }.allowsHitTesting(false)
                }
            }
            VStack(spacing: 2) {
                ForEach(agents, id: \.self) { agent in
                    let amount = data.agents[agent]?.totals.knownTokens
                    let hasUsage = (amount ?? 0) > 0
                    Button {
                        usage.selectProvider(agent)
                    } label: {
                        HStack(spacing: 8) {
                            DashboardSwatch(color: palette.tint(for: agent), size: 10)
                            Text(agent.quotaName)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(hasUsage ? (percent(amount, of: total) ?? "—") : "—")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(hasUsage ? palette.primaryText : palette.mutedText)
                        }
                        .padding(.vertical, 5).padding(.horizontal, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Filter by \(agent.quotaName)")
                }
            }
            Spacer(minLength: 4)
            Divider()
            HStack {
                Text("Click an agent row to filter workspace")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.mutedText)
                Spacer()
                if usage.source.providerID != nil {
                    Button {
                        usage.source = .all
                    } label: {
                        Text("Reset")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.accent)
                    }.buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity)
        .dashboardSurface()
        .accessibilityElement(children: .contain)
    }

    private func topProjects(_ data: WorkspaceAnalytics) -> some View {
        let ranked = data.projects.filter { $0.key != .unassigned }.sorted { a, b in
            let lhs = a.value.totals.knownTokens ?? -1, rhs = b.value.totals.knownTokens ?? -1
            return lhs == rhs ? data.projectName(a.key) < data.projectName(b.key) : lhs > rhs
        }
        let maxProjectTokens = max(1, ranked.compactMap { $0.value.totals.knownTokens }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Project usage")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text("Attributed workspace volume vs unassigned sessions")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
                Spacer()
                Button {
                    navigate(.projects)
                } label: {
                    Text("View all")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(red: 0x25/255.0, green: 0x63/255.0, blue: 0xEB/255.0))
                }.buttonStyle(.plain)
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                if ranked.isEmpty {
                    Text("No usage attributed to a project in this period.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.mutedText)
                } else {
                    ForEach(Array(ranked.prefix(4)), id: \.key) { id, projectUsage in
                        let agent = primaryAgent(for: id, in: data)
                        let agentTint = palette.tint(for: agent)
                        let count = projectUsage.totals.knownTokens ?? 0
                        let pct = Double(count) / Double(maxProjectTokens)
                        Button { openProject(id) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline) {
                                    HStack(spacing: 6) {
                                        Text(data.projectName(id))
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(palette.primaryText)
                                            .lineLimit(1)
                                        Text("· " + agent.quotaName)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(palette.mutedText)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Text(compact(projectUsage.totals.knownTokens))
                                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.primaryText)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.mutedText)
                                    }
                                }
                                ShareMeter(fraction: pct, tint: agentTint, height: 5)
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(data.projectName(id) + " · " + exactTokens(projectUsage.totals.knownTokens))
                    }
                }
            }
            .padding(16)

            Spacer(minLength: 4)

            if let unassigned = data.projects[.unassigned] {
                Divider()
                Button { openProject(.unassigned) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Unassigned activity")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                            Text("Sessions without workspace directory attribution")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.mutedText)
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Text(compact(unassigned.totals.knownTokens))
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.warning)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.warning)
                        }
                    }
                    .padding(16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(exactTokens(unassigned.totals.knownTokens) + " without an attributed project")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .dashboardSurface()
    }

    private func exactTokens(_ count: Int64?) -> String {
        count.map { numbers.exact($0) + " tokens" } ?? "Count unavailable"
    }

    private func primaryAgent(for project: ProjectSelection, in data: WorkspaceAnalytics) -> ProviderID {
        if let source = usage.source.providerID { return source }
        let matchedSessions = data.sessions.values.filter { data.sessionProjects[$0.id]?.contains(project) == true }
        let counts = Dictionary(grouping: matchedSessions, by: \.id.provider).mapValues { $0.count }
        return counts.max(by: { $0.value < $1.value })?.key ?? .codex
    }

    private struct CompositionPart: Identifiable {
        let title: String
        let color: Color
        let count: TokenTotal
        var id: String { title }
    }

    private func accounting(_ data: WorkspaceAnalytics) -> some View {
        let totals = data.usage.totals
        let total = totals.knownTokens ?? 0
        let parts = [
            CompositionPart(title: "Fresh input", color: Color(red: 0x25/255.0, green: 0x63/255.0, blue: 0xEB/255.0), count: totals.freshInput),
            CompositionPart(title: "Cache reads", color: palette.accent, count: totals.cachedInput),
            CompositionPart(title: "Cache writes", color: palette.warning, count: totals.cacheCreation),
            CompositionPart(title: "Output", color: palette.tint(for: .antigravity), count: totals.output)
        ]
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Token composition")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text("Fresh input, cache reads, cache writes, output, and reasoning")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
                Spacer()
                Text("Partial counts")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.warning)
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                if total > 0 {
                    GeometryReader { geometry in
                        HStack(spacing: 2) {
                            ForEach(parts) { part in
                                if let count = part.count.value, count > 0 {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(part.color)
                                        .frame(width: max(3, geometry.size.width * CGFloat(Double(count) / Double(total))))
                                }
                            }
                        }
                    }
                    .frame(height: 8)
                    .clipShape(Capsule())
                    .background(palette.elevatedSurface)
                }

                VStack(spacing: 0) {
                    ForEach(parts) { part in
                        HStack(spacing: 8) {
                            DashboardSwatch(color: part.color, size: 10)
                            Text(part.title)
                                .font(.system(size: 13))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(part.count.value.map(numbers.compact) ?? "0")
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
            .padding(16)

            Spacer(minLength: 4)

            Divider()

            VStack(spacing: 8) {
                let cacheShare: String = {
                    guard let read = totals.cachedInput.value, let input = totals.knownInputTokens, input > 0 else { return "Unavailable" }
                    return (Double(read) / Double(input)).formatted(.percent.precision(.fractionLength(0...1)))
                }()
                HStack {
                    Text("Cache share of recorded input")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Text(cacheShare)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
                HStack {
                    Text("Reasoning within output")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Text(totals.reasoning.value.map(numbers.compact) ?? "0")
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .dashboardSurface()
    }

    private func modelAndValue(_ data: WorkspaceAnalytics) -> some View {
        let models = Array(rankedModels(data).prefix(5))
        let leading = modelLeaders(models)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dashboardSurface()
        let trailing = valueAndQuotaCard(data.usage.totals)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dashboardSurface()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                leading
                trailing
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 14) { leading; trailing }
        }
    }

    private func valueAndQuotaCard(_ totals: UsageTotals) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Estimated API-equivalent value")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    navigate(.finances)
                } label: {
                    Text("Finances")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(red: 0x25/255.0, green: 0x63/255.0, blue: 0xEB/255.0))
                }.buttonStyle(.plain)
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                let (amountText, labelText) = estimatedHeadline(totals)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(amountText)
                        .font(.system(size: 26, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                    Text(labelText)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.mutedText)
                }
                HStack {
                    Text("\(totals.pricedRequests.formatted()) of \(totals.requestCount.formatted()) responses priced")
                    Spacer()
                    Text("Recorded charges: Unavailable")
                }
                .font(.system(size: 12))
                .foregroundStyle(palette.mutedText)
            }
            .padding(16)

            Spacer(minLength: 4)

            Divider()

            quotaPulse
                .padding(16)
        }
    }

    private var quotaPulse: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let agents = usage.source.providerID.map { [$0] } ?? [ProviderID.codex, ProviderID.antigravity]
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Live Provider Windows")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Button {
                        navigate(.providers)
                    } label: {
                        Text("All windows")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.accent)
                    }.buttonStyle(.plain)
                }
                ForEach(agents, id: \.self) { agent in
                    let quota = quotas.snapshot.quota(for: agent)
                    let window = quota?.tightestWindow
                    let remaining = window.flatMap { quota?.remaining(for: $0, at: context.date) }
                    Button { openQuotas(agent) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                HStack(spacing: 4) {
                                    Text(agent.quotaName)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.primaryText)
                                    if let window {
                                        Text("· " + window.title)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(palette.mutedText)
                                    }
                                }
                                Spacer()
                                if let remaining {
                                    Text(remaining >= 99.5 ? String(format: "%.0f%% left", remaining) : String(format: "%.1f%% left", remaining))
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.primaryText)
                                } else {
                                    Text(quota?.status(for: window, at: context.date).rawValue ?? "Unavailable")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.mutedText)
                                }
                            }
                            if let remaining {
                                ShareMeter(fraction: remaining / 100.0, tint: palette.tint(for: agent), height: 5)
                            } else {
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(palette.elevatedSurface)
                                    .frame(height: 5)
                            }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("View " + agent.quotaName + " allowance windows")
                }
            }
        }
    }

    private func modelLeaders(_ models: [(key: ProjectModelKey, value: ProjectUsage)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Model usage")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text("Highest-volume models across Codex and Antigravity")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
                Spacer()
                Button {
                    navigate(.models)
                } label: {
                    HStack(spacing: 3) {
                        Text("Compare models")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(red: 0x25/255.0, green: 0x63/255.0, blue: 0xEB/255.0))
                }.buttonStyle(.plain)
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                if models.isEmpty {
                    Text("No recorded models in this period.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.mutedText)
                        .padding(16)
                } else {
                    HStack {
                        Text("Model").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Agent").frame(width: 85, alignment: .leading)
                        Text("Cached").frame(width: 55, alignment: .trailing)
                        Text("Tokens").frame(width: 65, alignment: .trailing)
                        Text("Est. API Value").frame(width: 85, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.mutedText)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                    Divider()

                    ForEach(models, id: \.key) { key, usage in
                        let raw = key.model ?? "Unknown model"
                        let name = Self.modelName(raw)
                        let cached = usage.totals.cachedInput.value ?? 0
                        let input = usage.totals.knownInputTokens ?? 0
                        let cachePct = input > 0 ? (Double(cached) / Double(input)) * 100 : 0
                        Button {
                            navigate(.models)
                        } label: {
                            HStack {
                                Text(name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                HStack(spacing: 5) {
                                    DashboardSwatch(color: palette.tint(for: key.provider), size: 8)
                                    Text(key.provider.quotaName)
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.mutedText)
                                }
                                .frame(width: 85, alignment: .leading)
                                Text(String(format: "%.0f%%", cachePct))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(palette.mutedText)
                                    .frame(width: 55, alignment: .trailing)
                                Text(compact(usage.totals.knownTokens))
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.primaryText)
                                    .frame(width: 65, alignment: .trailing)
                                Text(formatModelCost(usage.totals.estimatedCosts))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(palette.mutedText)
                                    .frame(width: 85, alignment: .trailing)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if key != models.last?.key {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func formatModelCost(_ amounts: [String: CurrencyTotal]) -> String {
        guard let total = amounts["USD"] ?? amounts.values.first else { return "—" }
        let val = NSDecimalNumber(decimal: total.amount).doubleValue
        if val >= 1.0 {
            return String(format: "$%.2f", val)
        } else if val > 0 {
            return String(format: "$%.4f", val)
        } else {
            return "$0.00"
        }
    }

    private func estimatedHeadline(_ totals: UsageTotals) -> (amount: String, label: String) {
        if let usd = totals.estimatedCosts["USD"] ?? totals.estimatedCosts.values.first {
            let val = NSDecimalNumber(decimal: usd.amount).doubleValue
            return (String(format: "$%.4f", val), "USD (partial)")
        }
        return ("$0.0000", "USD (partial)")
    }

    private func tokenRows(_ t: UsageTotals) -> some View {
        Group {
            detailRow("Fresh input", value: t.freshInput.value.map(numbers.exact) ?? "Unavailable")
            detailRow("Cache reads", value: t.cachedInput.value.map(numbers.exact) ?? "Unavailable")
            detailRow("Cache writes", value: t.cacheCreation.value.map(numbers.exact) ?? "Unavailable")
            detailRow("Output", value: t.output.value.map(numbers.exact) ?? "Unavailable")
            detailRow("Reasoning within output", value: t.reasoning.value.map(numbers.exact) ?? "Unavailable")
        }.monospacedDigit()
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.accessibilityElement(children: .combine)
    }

    private func compact(_ value: Int64?) -> String {
        value.map(numbers.compact) ?? "—"
    }

    private func explorer(_ data: WorkspaceAnalytics) -> some View {
        let rows = explorerRows(data)
        let visible = sortOrder.isEmpty ? rows : rows.sorted(using: sortOrder)
        return VStack(alignment: .leading, spacing: 14) {
            if data.usage.totals.requestCount > 0 {
                if page == .models {
                    modelBreakdown(rows, total: data.usage.totals.knownTokens)
                } else {
                    let today = Calendar.current.startOfDay(for: .now)
                    ProjectHeatmap(days: range == .today ? [today: data.usage.totals] : data.buckets,
                                   showsTrend: false, today: today, range: range, selectedDay: $selectedDay)
                        .padding(16).dashboardSurface()
                }
            }
            HStack {
                DashboardSearch(placeholder: page == .models ? "Find model or agent" : "Find project, session, model, or agent", text: $search)
                    .frame(maxWidth: 440)
                Spacer(minLength: 6)
                Text("\(rows.count.formatted()) " + (page == .models ? "models" : "sessions"))
                    .font(.caption.monospaced()).foregroundStyle(palette.mutedText)
            }
            if data.usage.totals.requestCount == 0 { emptyState }
            else {
                if page == .activity, data.requestsWithoutSession > 0 {
                    Text("\(data.requestsWithoutSession.formatted()) responses have no session ID.").font(.caption).foregroundStyle(.secondary)
                }
                if visible.isEmpty {
                    ContentUnavailableView {
                        Label("No matching " + (page == .models ? "models" : "sessions"), systemImage: "magnifyingglass")
                    } actions: {
                        if !search.isEmpty || selectedDay != nil {
                            Button("Clear search and day filter") { search = ""; selectedDay = nil }
                        }
                    }.dashboardSurface()
                } else {
                    Group {
                        if page == .models {
                            Table(visible, selection: $selectedRow, sortOrder: $sortOrder) {
                                identityColumns
                                countColumns
                                TableColumn("Cached input", value: \.cacheSort) { Text($0.cacheLabel).monospacedDigit() }
                                    .width(min: 70, ideal: 85)
                                estimateColumn
                            }
                        } else {
                            Table(visible, selection: $selectedRow, sortOrder: $sortOrder) {
                                identityColumns
                                TableColumn("Model", value: \.modelName).width(min: 70, ideal: 100)
                                TableColumn("Last active", value: \.date) { row in
                                    Text(row.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                                }.width(min: 86, ideal: 128)
                                countColumns
                                estimateColumn
                            }
                        }
                    }.scrollContentBackground(.hidden)
                        .frame(height: CGFloat(min(16, visible.count)) * 26 + 42)
                        .clipShape(RoundedRectangle(cornerRadius: 10)).dashboardSurface()
                }
            }
        }
    }

    private func inspector(_ row: ExplorerRow, data: WorkspaceAnalytics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(page == .activity ? "Session inspector · \(row.date.formatted(date: .abbreviated, time: .shortened))" : "Model inspector")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Button {
                        selectedRow = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(palette.mutedText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close details")
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        DashboardSwatch(color: palette.tint(for: row.provider), size: 10)
                        Text(row.agentName + " · " + (row.rawModel.isEmpty ? "Model unavailable" : row.modelName))
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.mutedText)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 0) {
                    metricRow("Recorded tokens", value: exactTokens(row.totals.knownTokens), highlight: true)
                    Divider()
                    metricRow("Responses", value: row.responses.formatted(), highlight: true)
                    if row.responses > 0, let tokens = row.totals.knownTokens {
                        Divider()
                        let avg = Double(tokens) / Double(row.responses)
                        metricRow("Avg tokens / response", value: numbers.compact(Int64(avg)))
                    }
                    if let cachePct = cachePercent(row.totals) {
                        Divider()
                        metricRow("Cached input share", value: cachePct, valueColor: palette.accent)
                    }
                    Divider()
                    metricRow("Est. API value", value: row.estimated, highlight: true)
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .dashboardSurface()

                if case .session(let key) = row.id {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Session ID").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.mutedText)
                        Text(key.session).font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.primaryText).textSelection(.enabled)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Token breakdown").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.primaryText)
                    tokenRows(row.totals)
                }
                .padding(12)
                .dashboardSurface()

                if row.title == "Unassigned" || row.projects.contains(.unassigned) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.warning)
                        Text("No Git root or workspace folder was captured for this session. Bind an Antigravity workspace rule in Settings to attribute future runs.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.warning)
                    }
                    .padding(10)
                    .background(palette.warning.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.warning.opacity(0.25), lineWidth: 1))
                }

                if row.incomplete > 0 {
                    Text("\(row.incomplete) responses with partial counts").font(.caption).foregroundStyle(palette.mutedText)
                }

                ForEach(row.projects) { project in
                    Button {
                        openProject(project)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Open " + data.projectName(project))
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.link)
                }
            }
            .padding(16)
        }
        .background(palette.background)
        .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
    }

    private func metricRow(_ title: String, value: String, highlight: Bool = false, valueColor: Color? = nil) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(palette.mutedText)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: highlight ? .semibold : .regular, design: .monospaced))
                .foregroundStyle(valueColor ?? palette.primaryText)
        }
        .padding(.vertical, 8)
    }

    private func cachePercent(_ totals: UsageTotals) -> String? {
        guard let cached = totals.cachedInput.value, let total = totals.knownTokens, total > 0 else { return nil }
        let pct = (Double(cached) / Double(total)) * 100.0
        return String(format: "%.1f%%", pct)
    }

    @TableColumnBuilder<ExplorerRow, KeyPathComparator<ExplorerRow>>
    private var identityColumns: some TableColumnContent<ExplorerRow, KeyPathComparator<ExplorerRow>> {
        TableColumn(page == .models ? "Model" : "Project", value: \.title).width(min: 105, ideal: 180)
        TableColumn("Agent", value: \.agentName) { row in
            HStack(spacing: 6) {
                DashboardSwatch(color: palette.tint(for: row.provider))
                Text(row.agentName)
            }
        }.width(min: 84, ideal: 105)
    }

    @TableColumnBuilder<ExplorerRow, KeyPathComparator<ExplorerRow>>
    private var countColumns: some TableColumnContent<ExplorerRow, KeyPathComparator<ExplorerRow>> {
        TableColumn("Tokens", value: \.tokenSort) { row in
            Text(compact(row.totals.knownTokens)).monospacedDigit().help(exactTokens(row.totals.knownTokens))
        }.width(min: 55, ideal: 75)
        TableColumn("Responses", value: \.responses) { Text($0.responses.formatted()).monospacedDigit() }.width(min: 68, ideal: 80)
    }

    @TableColumnBuilder<ExplorerRow, KeyPathComparator<ExplorerRow>>
    private var estimateColumn: some TableColumnContent<ExplorerRow, Never> {
        TableColumn("Est. API value") { Text($0.estimated).monospacedDigit() }.width(min: 80, ideal: 110)
    }

    private func matches(_ text: String) -> Bool {
        search.isEmpty || text.localizedCaseInsensitiveContains(search)
    }

    private func rankedModels(_ data: WorkspaceAnalytics) -> [(key: ProjectModelKey, value: ProjectUsage)] {
        data.models.sorted {
            let left = $0.value.totals.knownTokens ?? 0, right = $1.value.totals.knownTokens ?? 0
            if left != right { return left > right }
            return ($0.key.model ?? "", $0.key.provider.rawValue) < ($1.key.model ?? "", $1.key.provider.rawValue)
        }
    }

    private func explorerRows(_ data: WorkspaceAnalytics) -> [ExplorerRow] {
        if page == .models {
            return rankedModels(data).compactMap { key, usage in
                let raw = key.model ?? "Unknown model"
                let name = Self.modelName(raw)
                guard matches([raw, name, key.provider.quotaName].joined(separator: " ")) else { return nil }
                return ExplorerRow(id: .model(key), title: name, provider: key.provider, rawModel: raw, modelName: name,
                                   date: .distantPast, usage: usage, projects: [])
            }
        }
        return data.sessions.values.compactMap { session -> ExplorerRow? in
            if let selectedDay, !Calendar.current.isDate(session.last, inSameDayAs: selectedDay) { return nil }
            let projects = (data.sessionProjects[session.id] ?? []).sorted { data.projectName($0) < data.projectName($1) }
            let title = projects.map(data.projectName).joined(separator: ", ")
            let raw = session.models.sorted().joined(separator: ", ")
            let model = session.models.sorted().map(Self.modelName).joined(separator: ", ")
            guard matches([title, raw, model, session.id.provider.quotaName, session.id.session].joined(separator: " ")) else { return nil }
            return ExplorerRow(id: .session(session.id), title: title, provider: session.id.provider, rawModel: raw,
                               modelName: model.isEmpty ? "Unavailable" : model, date: session.last, usage: session.usage, projects: projects)
        }.sorted { $0.date == $1.date ? $0.title < $1.title : $0.date > $1.date }
    }

    private static func modelName(_ raw: String) -> String {
        raw.split(separator: "-").map { word in
            if word.lowercased() == "gpt" { return "GPT" }
            if word.allSatisfy({ !$0.isUppercase }) { return word.prefix(1).uppercased() + word.dropFirst() }
            return String(word)
        }.joined(separator: " ")
    }

    private func modelBreakdown(_ rows: [ExplorerRow], total: Int64?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    modelBreakdownTitle.fixedSize()
                    Spacer(minLength: 8)
                    modelLayoutPicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    modelBreakdownTitle
                    modelLayoutPicker
                }
            }
            Divider()
            if showsModelMatrix {
                modelMatrix(rows)
            } else {
                distribution(rows: rows, total: total)
            }
        }.padding(16).dashboardSurface()
    }

    private var modelBreakdownTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(showsModelMatrix ? "Model × Agent Allocation Matrix" : "Model distribution")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(showsModelMatrix ? "Intensity scaled by recorded volume" : "Share of recorded tokens")
                .font(.system(size: 12))
                .foregroundStyle(palette.mutedText)
        }
    }

    private var modelLayoutPicker: some View {
        Picker("Model view", selection: $showsModelMatrix) {
            Text("Distribution").tag(false)
            Text("Model × Agent Matrix").tag(true)
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    @ViewBuilder
    private func distribution(rows: [ExplorerRow], total: Int64?) -> some View {
        if let total, total > 0 {
            let measured = rows.filter { $0.tokenSort >= 0 }
            let maxTokens = max(1, measured.map(\.tokenSort).max() ?? 1)
            VStack(spacing: 12) {
                ForEach(Array(measured.prefix(6))) { row in
                    let fraction = Double(row.tokenSort) / Double(total)
                    let widthPct = Double(row.tokenSort) / Double(maxTokens)
                    Button { selectedRow = row.id } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 7) {
                                Text(row.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                                Text("· " + row.agentName)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.mutedText)
                                    .lineLimit(1)
                                Spacer(minLength: 3)
                                Text(compact(row.totals.knownTokens))
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.primaryText)
                                Text(fraction.formatted(.percent.precision(.fractionLength(0...1))))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(palette.mutedText)
                                    .frame(minWidth: 44, alignment: .trailing)
                            }
                            ShareMeter(fraction: widthPct, tint: palette.tint(for: row.provider), height: 7)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(row.rawModel + " · " + exactTokens(row.totals.knownTokens))
                }
            }
            if measured.count > 6 {
                Divider()
                let otherTokens = measured.dropFirst(6).reduce(Int64(0)) { $0 + $1.tokenSort }
                HStack {
                    Text("\(measured.count - 6) more model and agent combinations")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Text(compact(otherTokens) + " tokens")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.mutedText)
                }
            }
            if measured.isEmpty { Text("No matching measured models").font(.system(size: 12.5)).foregroundStyle(palette.mutedText) }
        } else { Text("No measured token share for this period.").font(.system(size: 12.5)).foregroundStyle(palette.mutedText) }
    }

    private func modelMatrix(_ rows: [ExplorerRow]) -> some View {
        let agents = ProviderID.allCases.filter { agent in rows.contains { $0.provider == agent } }
        let groups = Dictionary(grouping: rows, by: \.rawModel)
        let models = groups.keys.sorted {
            let lhs = groups[$0]?.first?.tokenSort ?? -1
            let rhs = groups[$1]?.first?.tokenSort ?? -1
            return lhs == rhs ? $0.localizedStandardCompare($1) == .orderedAscending : lhs > rhs
        }
        let peak = max(1, rows.map(\.tokenSort).max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            if models.isEmpty {
                Text("No matching models").font(.callout).foregroundStyle(palette.mutedText)
            } else {
                ScrollView(.horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
                        GridRow {
                            Text("Model").frame(minWidth: 145, alignment: .leading)
                            ForEach(agents, id: \.self) { agent in
                                HStack(spacing: 4) {
                                    DashboardSwatch(color: palette.tint(for: agent), size: 6)
                                    Text(agent.quotaName)
                                }.frame(minWidth: 82).fixedSize()
                            }
                        }.font(.caption.weight(.medium)).foregroundStyle(palette.mutedText)
                        ForEach(models, id: \.self) { model in
                            GridRow {
                                Text(Self.modelName(model)).font(.callout).lineLimit(1)
                                    .frame(minWidth: 145, maxWidth: 215, alignment: .leading).help(model)
                                ForEach(agents, id: \.self) { agent in
                                    matrixCell(groups[model]?.first { $0.provider == agent }, peak: peak)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func matrixCell(_ row: ExplorerRow?, peak: Int64) -> some View {
        if let row {
            measuredMatrixCell(row, peak: peak)
        } else {
            matrixTile("—", tint: palette.elevatedSurface.opacity(0.4))
                .foregroundStyle(palette.mutedText)
                .accessibilityLabel("No recorded usage")
        }
    }

    private func measuredMatrixCell(_ row: ExplorerRow, peak: Int64) -> some View {
        let strength = Double(max(0, row.tokenSort)) / Double(peak)
        let tint = palette.tint(for: row.provider).opacity(0.10 + 0.28 * strength)
        let count = exactTokens(row.totals.knownTokens)
        let detail = row.agentName + " · " + count
        return Button {
            selectedRow = row.id
        } label: {
            matrixTile(compact(row.totals.knownTokens), tint: tint)
        }.buttonStyle(.plain).help(detail)
            .accessibilityLabel(row.title + ", " + detail)
    }

    private func matrixTile(_ text: String, tint: Color) -> some View {
        Text(text).font(.system(.caption, design: .monospaced, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(tint, in: RoundedRectangle(cornerRadius: 4))
    }

    private struct ExplorerRow: Identifiable {
        enum ID: Hashable { case model(ProjectModelKey), session(ProjectSessionKey) }
        let id: ID
        let title: String
        let provider: ProviderID
        let rawModel: String
        let modelName: String
        let date: Date
        let usage: ProjectUsage
        let projects: [ProjectSelection]
        var totals: UsageTotals { usage.totals }
        var incomplete: Int { usage.incompleteRequests }
        var agentName: String { provider.quotaName }
        var tokenSort: Int64 { totals.knownTokens ?? -1 }
        var responses: Int { totals.requestCount }
        var cacheSort: Double {
            guard let cached = totals.cachedInput.value, let input = totals.knownInputTokens, input > 0 else { return -1 }
            return Double(cached) / Double(input)
        }
        var cacheLabel: String { cacheSort >= 0 ? cacheSort.formatted(.percent.precision(.fractionLength(0...1))) : "—" }
        var estimated: String { BillingAmount.summary(totals.estimatedCosts, requests: responses) }
    }
}

private enum OverviewChartView: String, CaseIterable {
    case trend = "Trend"
    case agents = "Agent split"
    case composition = "Token composition"
    case value = "Estimated API value"
}

private struct WorkspaceHistoryChart: View {
    struct Sample: Identifiable {
        let date: Date
        let series: String
        let value: Double
        let reading: String
        var id: String { "\(date.timeIntervalSinceReferenceDate)/\(series)" }
    }

    let data: WorkspaceAnalytics
    let range: OverviewRange
    let measure: OverviewChartView
    @State private var currency = "USD"
    @State private var selectedDate: Date?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    private var palette: TokenlyPalette { .init(colorScheme: scheme, referenceDashboard: referenceDashboard) }
    private var unit: Calendar.Component { range == .allTime ? .month : range == .today ? .hour : .day }
    private var timeAxis: ClosedRange<Date> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let start = range == .allTime ? data.history.keys.min() ?? today :
            calendar.date(byAdding: .day, value: 1 - range.dayCount, to: today) ?? today
        let end = calendar.dateInterval(of: range == .allTime ? .month : .day, for: today)?.end ?? Date.now
        return start...max(end, start)
    }

    private var categories: [(String, Color)] {
        if measure == .composition {
            return [("Fresh input", palette.tint(for: .geminiCLI)), ("Cache reads", palette.accent),
                    ("Cache writes", palette.tint(for: .claudeCode)), ("Output", palette.tint(for: .antigravity))]
        }
        return ProviderID.allCases.filter { data.agents[$0] != nil }.map { ($0.quotaName, palette.tint(for: $0)) }
    }

    private func samples(in currency: String) -> [Sample] {
        data.history.keys.sorted().flatMap { date -> [Sample] in
            guard let agents = data.history[date] else { return [] }
            if measure == .composition {
                let fields: [KeyPath<UsageTotals, TokenTotal>] = [\.freshInput, \.cachedInput, \.cacheCreation, \.output]
                return zip(categories, fields).compactMap { category, field in
                    let values = agents.values.compactMap { $0[keyPath: field].value }
                    guard !values.isEmpty else { return nil }
                    let count = values.reduce(0, +)
                    return Sample(date: date, series: category.0, value: Double(count), reading: count.formatted() + " tokens")
                }
            }
            return ProviderID.allCases.compactMap { agent in
                guard let totals = agents[agent] else { return nil }
                if measure == .value {
                    guard let amount = totals.estimatedCosts[currency] else { return nil }
                    return Sample(date: date, series: agent.quotaName, value: NSDecimalNumber(decimal: amount.amount).doubleValue,
                                  reading: BillingAmount.format(amount.amount, currency: currency))
                }
                guard let count = totals.knownTokens else { return nil }
                return Sample(date: date, series: agent.quotaName, value: Double(count), reading: count.formatted() + " tokens")
            }
        }
    }

    var body: some View {
        let currencies = data.usage.totals.estimatedCosts.keys.sorted()
        let chosen = currencies.contains(currency) ? currency : currencies.first ?? currency
        let points = samples(in: chosen)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(measure.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(range == .today ? "Hourly" : range == .allTime ? "Monthly" : "Daily").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if measure == .value, currencies.count > 1 {
                    Picker("Currency", selection: Binding(get: { chosen }, set: { currency = $0 })) {
                        ForEach(currencies, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().fixedSize()
                }
            }
            Divider()
            if points.isEmpty {
                Text(measure == .value ? "No priced usage for this selection." : "No reported token counts for this selection.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Chart(points) { point in
                    if measure == .composition {
                        BarMark(x: .value("Period", point.date, unit: unit), y: .value("Tokens", point.value))
                            .foregroundStyle(by: .value("Component", point.series))
                            .accessibilityValue(point.series + ", " + point.reading)
                    } else {
                        BarMark(x: .value("Period", point.date, unit: unit), y: .value(measure == .value ? chosen : "Tokens", point.value))
                            .foregroundStyle(by: .value("Agent", point.series))
                            .accessibilityValue(point.series + ", " + point.reading)
                    }
                }
                .chartXScale(domain: timeAxis)
                .chartForegroundStyleScale(domain: categories.map(\.0), range: categories.map(\.1))
                .chartXSelection(value: $selectedDate)
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                    AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.notation(.compactName))
                } }
                .frame(height: 182)
                if let selectedDate, let start = Calendar.current.dateInterval(of: unit, for: selectedDate)?.start {
                    let readings = points.filter { $0.date == start }.map { $0.series + " " + $0.reading }
                    Text(readings.isEmpty ? "No recorded values" : readings.joined(separator: "  ·  "))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if measure == .value {
                    Text("\(data.usage.totals.estimatedCosts[chosen]?.recordedRequests ?? 0) of \(data.usage.totals.requestCount) responses priced in \(chosen)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
