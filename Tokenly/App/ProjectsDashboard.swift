import Charts
import SwiftUI
import UniformTypeIdentifiers

struct ProjectsDashboard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    @Bindable var model: ProjectAnalyticsModel
    let usage: UsageOverviewModel
    @State private var addingFolder = false
    @State private var edit: ProjectEditor?
    @AppStorage("projectGridLayout") private var gridLayout = true
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
    @State private var hideUnavailable = false
    @State private var search = ""
    @State private var agent: ProviderID?
    @State private var sessionLimit = 20
    @State private var gridColumns = 1

    private struct ProjectGridWidth: PreferenceKey {
        static let defaultValue = 1
        static func reduce(value: inout Int, nextValue: () -> Int) { value = nextValue() }
    }

    private var palette: TokenlyPalette { TokenlyPalette(colorScheme: colorScheme, referenceDashboard: referenceDashboard) }
    private var projects: [TrackedProject] {
        model.reports?.catalog.projects.filter { $0.mergedInto == nil } ?? []
    }
    private var currentProject: TrackedProject? {
        guard case .project(let id) = model.selection else { return nil }
        return projects.first { $0.id == id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let issue = model.issue {
                    HStack {
                        Label(issue, systemImage: "exclamationmark.circle")
                        Button("Retry", action: model.refresh)
                    }.font(.callout)
                }
                if let selection = model.selection {
                    detailControls
                    detailAgentPicker
                    if let reports = model.reports {
                        let report = reports.reports[selection] ?? ProjectReport()
                        summary(report)
                        ProjectHeatmap(days: report.days.mapValues(\.totals), today: reports.today, range: model.range)
                            .padding(16).dashboardSurface()
                        breakdowns(report)
                        sessions(report)
                    } else if model.issue == nil {
                        ProgressView("Loading project usage…").padding(.vertical)
                    }
                } else {
                    directory
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .id(model.selection)
        .background(palette.background)
        .fileImporter(isPresented: $addingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { apply(.create(folder)) }
        }
        .sheet(item: $edit) { editor in
            ProjectEditSheet(editor: editor, projects: projects, model: model) { change in
                if await model.apply(change, usage: usage) { edit = nil }
            }
        }
        .onChange(of: model.selection) { sessionLimit = 20 }
        .onChange(of: model.range) { sessionLimit = 20 }
    }

    private var detailAgentPicker: some View {
        Picker("Usage from", selection: Binding(get: { model.provider }, set: {
            model.open(model.selection, range: model.range, provider: $0)
        })) {
            Text("All agents").tag(nil as ProviderID?)
            ForEach(ProviderID.allCases, id: \.self) { Text($0.quotaName).tag(Optional($0)) }
        }.fixedSize()
    }

    private var detailControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                backButton
                Spacer(minLength: 12)
                datePicker
                managementMenu
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    backButton
                    Spacer()
                    managementMenu
                }
                datePicker
            }
        }
    }

    private var backButton: some View {
        Button("All projects", systemImage: "chevron.left") { model.open(nil) }
            .fixedSize()
    }

    private var datePicker: some View {
        DashboardPeriodControl(selection: Binding(get: { model.range }, set: { model.selectRange($0) }))
    }

    private var managementMenu: some View {
        Menu {
            Button("Add workspace…", systemImage: "folder.badge.plus") { addingFolder = true }
            if let currentProject {
                Button("Rename…", systemImage: "pencil") { edit = .rename(currentProject) }
                Button("Merge into another project…", systemImage: "arrow.triangle.merge") {
                    edit = .merge(currentProject)
                }.disabled(projects.count < 2)
            }
            let merged = model.reports?.catalog.projects.filter { $0.mergedInto != nil } ?? []
            if !merged.isEmpty {
                Menu("Restore merged project") {
                    ForEach(merged) { project in
                        Button(project.name) { apply(.restore(project.id)) }
                    }
                }
            }
        } label: {
            Label("Manage projects", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }
        .fixedSize()
        .disabled(model.isSaving)
    }

    private var directory: some View {
        VStack(alignment: .leading, spacing: 15) {
            let workspaces = model.directory?.filter { $0.id != .unassigned } ?? []
            let recordedCount = workspaces.count { $0.activity.totals.knownTokens != nil }
            HStack(alignment: .top) {
                DashboardHeading("Project directory", model.directory == nil
                    ? "Workspaces ordered by most recent activity."
                    : "Recent activity first · \(recordedCount) of \(workspaces.count) projects with recorded counts")
                Spacer()
                managementMenu
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    projectSearch.frame(minWidth: 130, maxWidth: 350)
                    Spacer(minLength: 4)
                    directoryFilters
                }
                VStack(alignment: .leading, spacing: 8) {
                    projectSearch
                    directoryFilters
                }
            }
            if let directory = model.directory {
                let entries = directory.filter { entry in
                    (search.isEmpty || entry.name.localizedCaseInsensitiveContains(search)) &&
                        (agent.map { entry.activity.providers.contains($0) } ?? true) &&
                        (!hideUnavailable || entry.id == .unassigned || entry.activity.totals.knownTokens != nil)
                }
                let projects = entries.filter { $0.id != .unassigned }
                if projects.isEmpty {
                    ContentUnavailableView {
                        Label(directory.isEmpty ? "No projects yet" : "No matching projects", systemImage: "folder")
                    } description: {
                        Text(directory.isEmpty ? "Projects appear as Tokenly finds workspace activity." : "Try a different name or agent.")
                    } actions: {
                        if !search.isEmpty || agent != nil || hideUnavailable {
                            Button("Reset filters") { search = ""; agent = nil; hideUnavailable = false }
                        }
                    }.dashboardSurface()
                } else if gridLayout {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
                                              count: gridColumns), spacing: 14) {
                        ForEach(projects) { projectCard($0) }
                    }
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: ProjectGridWidth.self, value: max(1, min(3, Int((geometry.size.width + 14) / 288))))
                        }
                    }
                    .onPreferenceChange(ProjectGridWidth.self) { gridColumns = $0 }
                } else {
                    projectTable(projects)
                }
                if let unassigned = entries.first(where: { $0.id == .unassigned }) {
                    directoryRow(unassigned).dashboardSurface()
                }
            } else if model.issue == nil {
                ProgressView("Loading projects…").padding(.vertical)
            }
        }
    }

    private var projectSearch: some View { DashboardSearch(placeholder: "Find a project", text: $search) }

    private var directoryFilters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { unavailableToggle; agentPicker; layoutPicker }.fixedSize()
            VStack(alignment: .leading, spacing: 8) {
                HStack { agentPicker; layoutPicker }.fixedSize()
                unavailableToggle
            }
        }
    }

    private var unavailableToggle: some View {
        Toggle("Hide unavailable", isOn: $hideUnavailable).toggleStyle(.checkbox).controlSize(.small).fixedSize()
    }

    private func projectTable(_ projects: [ProjectDirectoryEntry]) -> some View {
        Table(projects) {
            TableColumn("Project") { entry in
                Button(entry.name) { model.open(entry.id) }.buttonStyle(.link)
            }.width(min: 100, ideal: 150)
            TableColumn("Agents") { entry in
                Text(ProviderID.allCases.filter(entry.activity.providers.contains).map(\.quotaName).joined(separator: ", "))
            }.width(min: 78, ideal: 100)
            TableColumn("Last active") { entry in
                Text(entry.activity.lastActivity?.formatted(date: .abbreviated, time: .omitted) ?? "Unavailable")
            }.width(min: 75, ideal: 100)
            TableColumn("Recorded tokens") { entry in
                tableCount(entry.activity.totals.knownTokens)
            }.width(min: 88, ideal: 105)
            TableColumn("Input tokens") { tableCount($0.activity.totals.knownInputTokens) }.width(min: 72, ideal: 90)
            TableColumn("Output tokens") { tableCount($0.activity.totals.output.value) }.width(min: 75, ideal: 90)
            TableColumn("Est. API value") { entry in
                Text(costLabel(entry.activity.totals.estimatedCosts, requests: entry.activity.totals.requestCount)).monospacedDigit()
            }.width(min: 77, ideal: 110)
        }.scrollContentBackground(.hidden)
            .frame(height: CGFloat(min(14, projects.count)) * 26 + 42)
            .clipShape(RoundedRectangle(cornerRadius: 10)).dashboardSurface()
    }

    private func tableCount(_ count: Int64?) -> some View {
        Text(count.map(numbers.compact) ?? "—").monospacedDigit().help(tokenLabel(count))
            .accessibilityLabel(tokenLabel(count))
    }

    private var agentPicker: some View {
        AgentFilterMenu(provider: $agent, title: "Find projects used with this agent. Totals include all agents.", all: "Any agent")
    }

    private var layoutPicker: some View {
        Picker("Project layout", selection: $gridLayout) {
            Label("Cards", systemImage: "square.grid.2x2").tag(true)
            Label("Table", systemImage: "tablecells").tag(false)
        }.pickerStyle(.segmented).labelsHidden().fixedSize().help("Project layout")
    }

    private func projectCard(_ entry: ProjectDirectoryEntry) -> some View {
        let activity = entry.activity
        let totals = activity.totals
        let agents = ProviderID.allCases.filter(activity.providers.contains)
        let tint = agents.first.map(palette.tint(for:)) ?? palette.mutedText
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let recent = activity.dailyTotals.filter { $0.key >= weekStart && $0.key <= today }
            .values.compactMap(\.knownTokens)
        return Button { model.open(entry.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(entry.name).font(.system(size: 15, weight: .semibold)).lineLimit(1).help(entry.name)
                        Spacer(minLength: 4)
                        if let day = activity.lastActivity {
                            Text(day, format: .dateTime.month(.abbreviated).day().year())
                                .font(.caption2.monospaced()).foregroundStyle(palette.mutedText).fixedSize()
                        }
                        Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(palette.mutedText)
                    }
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Recorded tokens").font(.caption).foregroundStyle(palette.mutedText)
                            Text(totals.knownTokens.map(numbers.compact) ?? "Unavailable")
                                .font(.system(size: 22, weight: .semibold, design: .monospaced)).lineLimit(1)
                                .minimumScaleFactor(0.65).help(tokenLabel(totals.knownTokens))
                        }
                        Spacer()
                        if activity.dailyTotals.count > 1 {
                            let days = activity.dailyTotals.keys.sorted().suffix(14)
                            Chart(Array(days), id: \.self) { day in
                                if let count = activity.dailyTotals[day]?.knownTokens {
                                    BarMark(x: .value("Day", day.formatted(.iso8601.year().month().day())),
                                            y: .value("Tokens", count), width: 4)
                                        .foregroundStyle(tint).cornerRadius(1.5)
                                }
                            }.chartXAxis(.hidden).chartYAxis(.hidden).frame(width: 76, height: 28)
                                .accessibilityLabel("Tokens on the last 14 recorded days")
                        }
                    }
                    if totals.knownTokens != nil {
                        Text((totals.knownInputTokens.map(numbers.compact) ?? "—") + " in · " +
                             (totals.output.value.map(numbers.compact) ?? "—") + " out")
                            .monospacedDigit()
                            .help("Input: " + tokenLabel(totals.knownInputTokens) + " · Output: " + tokenLabel(totals.output.value))
                    } else {
                        Text("No token counts recorded")
                    }
                    if !totals.estimatedCosts.isEmpty {
                        Text("Est. API value · " + costLabel(totals.estimatedCosts, requests: totals.requestCount))
                    }
                }.font(.caption).padding(15)
                Spacer(minLength: 0)
                Divider()
                HStack(spacing: 6) {
                    ForEach(agents, id: \.self) { agent in DashboardSwatch(color: palette.tint(for: agent)) }
                    Text(agents.isEmpty ? "No agent recorded" : agents.map(\.quotaName).joined(separator: " · "))
                        .lineLimit(1)
                    Spacer(minLength: 3)
                    if !recent.isEmpty {
                        Text(numbers.compact(recent.reduce(0, +)) + " (7d)")
                            .monospacedDigit().foregroundStyle(palette.accent)
                            .help("Recorded tokens over the last seven calendar days")
                    }
                }.font(.caption).foregroundStyle(palette.mutedText)
                    .padding(.horizontal, 15).padding(.vertical, 10)
            }.frame(maxWidth: .infinity, minHeight: 155, maxHeight: .infinity, alignment: .topLeading)
                .dashboardSurface().contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    private func directoryRow(_ entry: ProjectDirectoryEntry) -> some View {
        let activity = entry.activity
        let providers = ProviderID.allCases.filter(activity.providers.contains)
        return Button { model.open(entry.id) } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: entry.id == .unassigned ? "tray" : "folder")
                    .foregroundStyle(palette.warning)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        directoryTitle("Activity without a project", providers: providers, lastActivity: activity.lastActivity)
                            .frame(minWidth: 110, alignment: .leading)
                        Spacer(minLength: 0)
                        directoryMetrics(activity)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        directoryTitle("Activity without a project", providers: providers, lastActivity: activity.lastActivity)
                        directoryMetrics(activity)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func directoryTitle(_ name: String, providers: [ProviderID], lastActivity: Date?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.headline).lineLimit(1)
            if !providers.isEmpty {
                Text(providers.map(\.quotaName).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let lastActivity {
                Text(lastActivity, format: .dateTime.day().month(.abbreviated).year())
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityLabel("Last active \(lastActivity.formatted(date: .abbreviated, time: .omitted))")
            }
        }
    }

    private func directoryMetrics(_ activity: ProjectDirectoryActivity) -> some View {
        HStack(spacing: 14) {
            directoryMetric("Input tokens", value: activity.totals.knownInputTokens)
            directoryMetric("Output tokens", value: activity.totals.output.value)
        }
    }

    private func directoryMetric(_ title: String, value: Int64?) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(tokenLabel(value)).font(.callout.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 88, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    private func summary(_ report: ProjectReport) -> some View {
        let totals = report.usage.totals
        return VStack(alignment: .leading, spacing: 10) {
            Text(currentProject?.name ?? "Unassigned")
                .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 18) {
                metric("Recorded tokens", tokenLabel(totals.knownTokens))
                metric("Model requests", totals.requestCount.formatted())
                metric("Sessions", report.sessions.count.formatted())
            }
            if report.usage.incompleteRequests > 0 {
                Text("\(report.usage.incompleteRequests.formatted()) requests with partial or missing token counts")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            DisclosureGroup("Token and cost breakdown") { tokenDetails(totals).padding(.top, 8) }
        }
        .padding(16)
        .dashboardSurface()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func tokenDetails(_ totals: UsageTotals) -> some View {
        let inputCoverage = totals.freshInput.recordedRequests == totals.requestCount
            && totals.cachedInput.recordedRequests == totals.requestCount
            && totals.cacheCreation.recordedRequests == totals.requestCount
        let cached = totals.cachedInput.value ?? 0
        let input = Double(cached) + Double(totals.freshInput.value ?? 0) + Double(totals.cacheCreation.value ?? 0)
        let cacheShare = inputCoverage && input > 0 ? (Double(cached) / input).formatted(.percent.precision(.fractionLength(0...1))) : nil
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
            GridRow {
                detail("Fresh input", tokenLabel(totals.freshInput.value))
                detail("Cached input", tokenLabel(totals.cachedInput.value))
            }
            GridRow {
                detail("Cache creation", tokenLabel(totals.cacheCreation.value))
                detail("Cache share of input", cacheShare ?? "Unavailable")
            }
            GridRow {
                detail("Output", tokenLabel(totals.output.value))
                detail("Reasoning within output", tokenLabel(totals.reasoning.value))
            }
            GridRow {
                detail("Est. API-equivalent value", costLabel(totals.estimatedCosts, requests: totals.requestCount))
                detail("Actual API spending", costLabel(totals.actualCosts, requests: totals.requestCount))
            }
        }.font(.caption)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title).foregroundStyle(.secondary); Spacer(minLength: 6); Text(value).monospacedDigit() }
            VStack(alignment: .leading) { Text(title).foregroundStyle(.secondary); Text(value).monospacedDigit() }
        }.accessibilityElement(children: .combine)
    }

    private func breakdowns(_ report: ProjectReport) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                providerBreakdown(report).frame(minWidth: 215)
                modelBreakdown(report).frame(minWidth: 235)
            }
            VStack(alignment: .leading, spacing: 16) {
                providerBreakdown(report)
                modelBreakdown(report)
            }
        }
    }

    private func providerBreakdown(_ report: ProjectReport) -> some View {
        breakdown("Providers") {
            ForEach(ProviderID.allCases.filter { report.providers[$0] != nil }, id: \.self) { provider in
                if let usage = report.providers[provider] {
                    breakdownRow(provider.quotaName, usage: usage, total: report.usage.totals.knownTokens)
                }
            }
            if report.providers.isEmpty { Text("No recorded activity").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func modelBreakdown(_ report: ProjectReport) -> some View {
        let keys = report.models.keys.sorted {
            let left = report.models[$0]?.totals.knownTokens ?? 0
            let right = report.models[$1]?.totals.knownTokens ?? 0
            if left != right { return left > right }
            return ($0.provider.rawValue, $0.model ?? "") < ($1.provider.rawValue, $1.model ?? "")
        }
        return breakdown("Models") {
            ForEach(keys, id: \.self) { key in
                if let usage = report.models[key] {
                    breakdownRow("\(key.model ?? "Model unavailable") · \(key.provider.quotaName)", usage: usage,
                                 total: report.usage.totals.knownTokens)
                }
            }
            if keys.isEmpty { Text("No recorded activity").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func breakdown<Content: View>(_ heading: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16).dashboardSurface()
    }

    private func breakdownRow(_ name: String, usage: ProjectUsage, total: Int64?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).lineLimit(1).help(name)
                Spacer()
                Text(tokenLabel(usage.totals.knownTokens)).monospacedDigit()
            }
            if let total, total > 0, let tokens = usage.totals.knownTokens {
                ProgressView(value: Double(tokens), total: Double(total))
                    .accessibilityHidden(true)
            }
            Text(requestLabel(usage.totals.requestCount)).foregroundStyle(.secondary)
        }.font(.caption).accessibilityElement(children: .combine)
    }

    private func sessions(_ report: ProjectReport) -> some View {
        let sorted = report.sessions.values.sorted {
            if $0.last != $1.last { return $0.last > $1.last }
            return ($0.id.provider.rawValue, $0.id.session) < ($1.id.provider.rawValue, $1.id.session)
        }
        return LazyVStack(alignment: .leading, spacing: 10) {
            Text("Sessions").font(.headline).accessibilityAddTraits(.isHeader)
            if sorted.isEmpty { Text("No sessions in this range").font(.caption).foregroundStyle(.secondary) }
            if report.requestsWithoutSession > 0 {
                Text("\(report.requestsWithoutSession.formatted()) requests have no reported session")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(sorted.prefix(sessionLimit)) { session in
                sessionRow(session)
                Divider()
            }
            if sorted.count > sessionLimit {
                Button("Show more sessions") { sessionLimit += 20 }
            }
        }
    }

    private func sessionRow(_ session: ProjectSessionReport) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text(session.id.session).font(.caption.monospaced()).textSelection(.enabled)
                    .accessibilityLabel("Session ID \(session.id.session)")
                Text("First recorded \(session.first.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                if !session.models.isEmpty {
                    Text(session.models.sorted().joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                }
                tokenDetails(session.usage.totals)
                Menu("Correct project") {
                    Button("Use recorded workspace") { apply(.assign(session.id, nil)) }
                    Button("Move to Unassigned") { apply(.assign(session.id, .unassigned)) }
                    if !projects.isEmpty { Divider() }
                    ForEach(projects) { project in
                        Button(project.name) { apply(.assign(session.id, .project(project.id))) }
                    }
                }.fixedSize().disabled(model.isSaving)
                if model.reports?.catalog.corrections[session.id] != nil {
                    Text("Manual assignment").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top, 6)
        } label: {
            HStack {
                Label(session.id.provider.quotaName, systemImage: session.id.provider.quotaSymbol)
                Text(session.last, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(session.usage.totals.knownTokens.map { "\($0.formatted()) tokens" } ?? "Tokens unavailable")
                    .monospacedDigit()
                if session.usage.totals.requestCount > 0 {
                    Text(requestLabel(session.usage.totals.requestCount))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }.font(.callout).accessibilityElement(children: .combine)
        }
    }

    private func apply(_ change: ProjectAnalyticsModel.Change) {
        Task { _ = await model.apply(change, usage: usage) }
    }

    private func tokenLabel(_ value: Int64?) -> String { value?.formatted() ?? "Unavailable" }

    private func requestLabel(_ count: Int) -> String {
        count == 1 ? "1 request" : "\(count.formatted()) requests"
    }

    private func costLabel(_ totals: [String: CurrencyTotal], requests: Int) -> String {
        BillingAmount.summary(totals, requests: requests)
    }
}

private enum ProjectEditor: Identifiable {
    case rename(TrackedProject)
    case merge(TrackedProject)

    var id: UUID {
        switch self {
        case .rename(let project), .merge(let project): project.id
        }
    }
}

private struct ProjectEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let editor: ProjectEditor
    let projects: [TrackedProject]
    let model: ProjectAnalyticsModel
    let save: (ProjectAnalyticsModel.Change) async -> Void
    @State private var name = ""
    @State private var target: UUID?
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch editor {
            case .rename(let project):
                Text("Rename project").font(.headline)
                TextField("Project name", text: $name)
                    .focused($nameFocused)
                    .onAppear {
                        name = project.name
                        nameFocused = true
                    }
                    .onSubmit { submitRename(project.id) }
                HStack {
                    Spacer()
                    cancel
                    Button("Save") { submitRename(project.id) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!validName || model.isSaving)
                }
            case .merge(let project):
                Text("Merge \(project.name)").font(.headline)
                Text("This moves its workspace activity and manual assignments into the selected project.")
                    .font(.callout).foregroundStyle(.secondary)
                Picker("Destination", selection: $target) {
                    Text("Choose a project").tag(nil as UUID?)
                    ForEach(projects.filter { $0.id != project.id }) { candidate in
                        Text(candidate.name).tag(candidate.id as UUID?)
                    }
                }
                HStack {
                    Spacer()
                    cancel
                    Button("Merge") {
                        if let target { Task { await save(.merge(project.id, target)) } }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(target == nil || model.isSaving)
                }
            }
            if let issue = model.issue { Text(issue).font(.caption).foregroundStyle(.secondary) }
        }.padding(22).frame(width: 440)
    }

    private var cancel: some View { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }

    private var validName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 100
    }

    private func submitRename(_ id: UUID) {
        Task {
            guard validName, !model.isSaving else { return }
            await save(.rename(id, name))
        }
    }
}
