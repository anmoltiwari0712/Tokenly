import SwiftUI
import UniformTypeIdentifiers

struct ProjectsDashboard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    @Bindable var model: ProjectAnalyticsModel
    let usage: UsageOverviewModel
    var embedded = false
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
    private var directoryEntry: ProjectDirectoryEntry? {
        model.directory?.first { $0.id == model.selection }
    }

    var body: some View {
        if embedded {
            dashboard
        } else {
            ScrollView { dashboard.padding(24) }
                .background(palette.background)
        }
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let issue = model.issue {
                HStack {
                    Label(issue, systemImage: "exclamationmark.circle")
                    Button("Retry", action: model.refresh)
                }.font(.callout)
            }
            if let selection = model.selection {
                detailHeader(selection)
                if let reports = model.reports {
                    let report = reports.reports[selection] ?? ProjectReport()
                    summary(report)
                    ProjectHeatmap(days: report.days.mapValues(\.totals), today: reports.today, range: model.range,
                                   workspaceTint: model.provider.map { TokenlyAgentId($0).tint(for: colorScheme) } ?? TokenlyPalette.green)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tokenlyCard()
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
        .id(model.selection)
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

    private func detailHeader(_ selection: ProjectSelection) -> some View {
        let name = directoryEntry?.name ?? currentProject?.name
        let agents = TokenlyAgentId.allCases.filter { directoryEntry?.activity.providers.contains($0.providerID) == true }
        return VStack(alignment: .leading, spacing: 12) {
            Button { model.open(nil) } label: {
                Label("All projects", systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tokenlyControlSurface()

            TokenlyHeader {
                VStack(alignment: .leading, spacing: 7) {
                    Text(name ?? (selection == .unassigned ? "Unassigned activity" : "Project details"))
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if !agents.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                ForEach(agents) { AgentSwatchLabel(agentId: $0) }
                            }.fixedSize()
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(agents) { AgentSwatchLabel(agentId: $0) }
                            }
                        }
                    }
                }
            } actions: {
                managementMenu
            }

            TokenlyHeader {
                TokenlyAgentMenuPicker(selection: Binding(
                    get: { model.provider.map(TokenlyAgentId.init) },
                    set: { model.open(model.selection, range: model.range, provider: $0?.providerID) }
                ), width: 140, height: 36)
                .help("Filter project usage by agent")
            } actions: {
                TokenlySegmentedControl(
                    options: OverviewRange.allCases,
                    selection: Binding(get: { model.range }, set: { model.selectRange($0) }),
                    title: "Date range", height: 36, label: \.rawValue
                )
            }
        }
    }

    private var managementMenu: some View {
        var items: [TokenlyMenuItem] = [.action("Add workspace…", icon: "folder.badge.plus") { addingFolder = true }]
        if let currentProject {
            items.append(.action("Rename…", icon: "pencil") { edit = .rename(currentProject) })
            items.append(.action("Merge into another project…", icon: "arrow.triangle.merge", enabled: projects.count >= 2) {
                edit = .merge(currentProject)
            })
        }
        let merged = model.reports?.catalog.projects.filter { $0.mergedInto != nil } ?? []
        if !merged.isEmpty {
            items.append(.submenu("Restore merged project", merged.map { project in
                .action(project.name) { apply(.restore(project.id)) }
            }))
        }
        return TokenlyMenuPicker(title: "Manage projects", selectedLabel: "Manage projects",
                                 leadingIcon: "ellipsis.circle", height: 36, items: items)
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
                Button(entry.name) { model.open(entry.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.primaryText)
            }.width(min: 110, ideal: 160)
            TableColumn("Primary Agent") { entry in
                let agent = entry.activity.providers.first ?? .codex
                HStack(spacing: 5) {
                    DashboardSwatch(color: palette.tint(for: agent), size: 8)
                    Text(agent.quotaName)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
            }.width(min: 90, ideal: 110)
            TableColumn("Last Active") { entry in
                Text(entry.activity.lastActivity?.formatted(date: .abbreviated, time: .omitted) ?? "Unavailable")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.mutedText)
            }.width(min: 75, ideal: 100)
            TableColumn("Recorded Tokens") { entry in
                Text(entry.activity.totals.knownTokens.map(numbers.compact) ?? "Unavailable")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.primaryText)
            }.width(min: 88, ideal: 110)
            TableColumn("Input / Output") { entry in
                let input = entry.activity.totals.knownInputTokens.map(numbers.compact) ?? "—"
                let output = entry.activity.totals.output.value.map(numbers.compact) ?? "—"
                Text("\(input) / \(output)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.mutedText)
            }.width(min: 85, ideal: 115)
            TableColumn("Est. API Value") { entry in
                Text(costLabel(entry.activity.totals.estimatedCosts, requests: entry.activity.totals.requestCount))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.mutedText)
            }.width(min: 80, ideal: 110)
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
        let primaryAgent = agents.first ?? .codex
        let tint = palette.tint(for: primaryAgent)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let recent = activity.dailyTotals.filter { $0.key >= weekStart && $0.key <= today }
            .values.compactMap(\.knownTokens)
        let recentSum = recent.reduce(0, +)
        let isAvailable = totals.knownTokens != nil

        return Button { model.open(entry.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1).help(entry.name)
                        Spacer(minLength: 4)
                        if let day = activity.lastActivity {
                            Text(day, format: .dateTime.month(.abbreviated).day().year())
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.mutedText).fixedSize()
                        }
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.mutedText)
                    }

                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Recorded tokens")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.mutedText)
                            Text(totals.knownTokens.map(numbers.compact) ?? "Unavailable")
                                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isAvailable ? palette.primaryText : palette.mutedText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65).help(tokenLabel(totals.knownTokens))
                        }
                        Spacer()
                        if activity.dailyTotals.count > 1 {
                            let days = activity.dailyTotals.keys.sorted().suffix(7)
                            let maxDaily = max(1, days.compactMap { activity.dailyTotals[$0]?.knownTokens }.max() ?? 1)
                            HStack(alignment: .bottom, spacing: 3) {
                                ForEach(Array(days), id: \.self) { day in
                                    let count = activity.dailyTotals[day]?.knownTokens ?? 0
                                    let h = max(2.0, (Double(count) / Double(maxDaily)) * 26.0)
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(count > 0 ? tint : palette.elevatedSurface)
                                        .frame(width: 5, height: h)
                                }
                            }
                            .frame(height: 28, alignment: .bottom)
                            .accessibilityLabel("Tokens on the last 7 recorded days")
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        if isAvailable {
                            Text((totals.knownInputTokens.map(numbers.compact) ?? "—") + " in · " +
                                 (totals.output.value.map(numbers.compact) ?? "—") + " out")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.mutedText)
                            if !totals.estimatedCosts.isEmpty {
                                HStack(spacing: 3) {
                                    Text("Est. API value · ")
                                        .foregroundStyle(palette.mutedText)
                                    Text(costLabel(totals.estimatedCosts, requests: totals.requestCount))
                                        .foregroundStyle(palette.primaryText)
                                }
                                .font(.system(size: 11.5, design: .monospaced))
                            }
                        } else {
                            Text("No token counts recorded")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.mutedText)
                        }
                    }
                }.padding(16)

                Spacer(minLength: 0)

                Divider()

                HStack(spacing: 6) {
                    DashboardSwatch(color: tint, size: 8)
                    Text(primaryAgent.quotaName)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                        .lineLimit(1)
                    Spacer(minLength: 3)
                    if recentSum > 0 {
                        Text(numbers.compact(recentSum) + " (7d)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.accent)
                            .help("Recorded tokens over the last seven calendar days")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity, alignment: .topLeading)
            .dashboardSurface().contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    private func directoryRow(_ entry: ProjectDirectoryEntry) -> some View {
        let activity = entry.activity
        let count = activity.totals.knownTokens
        let cost = costLabel(activity.totals.estimatedCosts, requests: activity.totals.requestCount)
        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Activity without a project")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Text("Sessions recorded outside a tracked workspace folder · \(cost) est. value")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.mutedText)
            }
            Spacer()
            HStack(spacing: 12) {
                Text(count.map(numbers.compact) ?? "0")
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.warning)
                Button {
                    model.open(entry.id)
                } label: {
                    Text("Inspect unassigned")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(palette.border, lineWidth: 1) }
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .dashboardSurface()
    }

    private func summary(_ report: ProjectReport) -> some View {
        let totals = report.usage.totals
        return VStack(alignment: .leading, spacing: 12) {
            TokenlyCardGrid(minimumColumnWidth: 158, maximumColumns: 4, spacing: 12) {
                metric("Recorded tokens", value: totals.knownTokens, icon: "waveform.path.ecg", tint: TokenlyPalette.green)
                metric("Input tokens", value: totals.knownInputTokens, icon: "arrow.down.left", tint: TokenlyPalette.indigo)
                metric("Output tokens", value: totals.output.value, icon: "arrow.up.right", tint: TokenlyPalette.blue)
                metric("Sessions", value: Int64(report.sessions.count), icon: "rectangle.stack",
                       tint: TokenlyPalette.amber, subtitle: requestLabel(totals.requestCount))
            }
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    Divider().overlay(TokenlyPalette.divider)
                    tokenDetails(totals)
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Token and cost breakdown").font(.system(size: 13, weight: .semibold))
                    if report.usage.incompleteRequests > 0 {
                        Text("\(report.usage.incompleteRequests.formatted()) requests with partial or missing token counts")
                            .font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
                    }
                }
            }
            .disclosureGroupStyle(ProjectDisclosureStyle())
            .tokenlySurface()
        }
    }

    private func metric(_ title: String, value: Int64?, icon: String, tint: Color, subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(TokenlyPalette.textSecondary)
                Spacer(minLength: 4)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
            }
            let display = value.map(numbers.compact) ?? "Unavailable"
            Text(display)
                .font(.system(size: 25, weight: .semibold, design: .monospaced))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
                .foregroundStyle(TokenlyPalette.textPrimary)
                .tokenlyMetricTransition(display)
                .accessibilityLabel(tokenLabel(value))
                .help(tokenLabel(value))
            if let subtitle {
                Text(subtitle).font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
            }
        }
        .tokenlyCard(padding: 15, fillRow: true)
        .accessibilityElement(children: .combine)
    }

    private func tokenDetails(_ totals: UsageTotals) -> some View {
        let inputCoverage = totals.freshInput.recordedRequests == totals.requestCount
            && totals.cachedInput.recordedRequests == totals.requestCount
            && totals.cacheCreation.recordedRequests == totals.requestCount
        let cached = totals.cachedInput.value ?? 0
        let input = Double(cached) + Double(totals.freshInput.value ?? 0) + Double(totals.cacheCreation.value ?? 0)
        let cacheShare = inputCoverage && input > 0 ? (Double(cached) / input).formatted(.percent.precision(.fractionLength(0...1))) : nil
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 9) {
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
            HStack {
                Text(title).foregroundStyle(TokenlyPalette.textSecondary)
                Spacer(minLength: 6)
                Text(value).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(TokenlyPalette.textSecondary)
                Text(value).monospacedDigit()
            }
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
                    breakdownRow(provider.quotaName, provider: provider, usage: usage, total: report.usage.totals.knownTokens)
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
                    breakdownRow(key.model ?? "Model unavailable", provider: key.provider, usage: usage,
                                 agentName: key.provider.quotaName,
                                 total: report.usage.totals.knownTokens)
                }
            }
            if keys.isEmpty { Text("No recorded activity").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func breakdown<Content: View>(_ heading: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(heading)
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tokenlyCard()
    }

    private func breakdownRow(_ name: String, provider: ProviderID, usage: ProjectUsage, agentName: String? = nil, total: Int64?) -> some View {
        let tint = TokenlyAgentId(provider).tint(for: colorScheme)
        let tokens = usage.totals.knownTokens
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tint)
                    .frame(width: 7, height: 7)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).fontWeight(.medium)
                    if let agentName { Text(agentName).foregroundStyle(TokenlyPalette.textSecondary) }
                }
                Spacer(minLength: 6)
                Text(tokens.map(numbers.compact) ?? "Unavailable")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityLabel(tokenLabel(tokens))
                    .help(tokenLabel(tokens))
            }
            if let total, total > 0, let tokens = usage.totals.knownTokens {
                HairlineProgressBar(progress: 100 * Double(tokens) / Double(total), color: tint, height: 5)
            }
            Text(requestLabel(usage.totals.requestCount)).foregroundStyle(TokenlyPalette.textSecondary)
        }.font(.caption).accessibilityElement(children: .combine)
    }

    private func sessions(_ report: ProjectReport) -> some View {
        let sorted = report.sessions.values.sorted {
            if $0.last != $1.last { return $0.last > $1.last }
            return ($0.id.provider.rawValue, $0.id.session) < ($1.id.provider.rawValue, $1.id.session)
        }
        return LazyVStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sessions").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if sorted.isEmpty {
                    Text("No sessions in this range").font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
                }
                if report.requestsWithoutSession > 0 {
                    Text("\(report.requestsWithoutSession.formatted()) requests have no reported session")
                        .font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
                }
            }
            .padding(16)
            ForEach(sorted.prefix(sessionLimit)) { session in
                Divider().overlay(TokenlyPalette.divider)
                sessionRow(session)
            }
            if sorted.count > sessionLimit {
                Button("Show more sessions") { sessionLimit += 20 }
                    .padding(16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tokenlySurface()
    }

    private func sessionRow(_ session: ProjectSessionReport) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    if !session.models.isEmpty {
                        Text(session.models.sorted().joined(separator: ", "))
                            .font(.system(size: 12, weight: .medium))
                    }
                    Text("First recorded \(session.first.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                    Text(session.id.session)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .accessibilityLabel("Session ID \(session.id.session)")
                }
                .foregroundStyle(TokenlyPalette.textSecondary)

                tokenDetails(session.usage.totals)
                TokenlyMenuPicker(title: "Correct project", selectedLabel: "Correct project",
                                  leadingIcon: "folder", height: 36, items: correctionItems(for: session.id))
                .disabled(model.isSaving)
                if model.reports?.catalog.corrections[session.id] != nil {
                    Text("Manual assignment").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(TokenlyPalette.surfaceMuted, in: RoundedRectangle(cornerRadius: 8))
        } label: {
            TokenlyHeader {
                VStack(alignment: .leading, spacing: 4) {
                    AgentSwatchLabel(agentId: TokenlyAgentId(session.id.provider))
                    Text(session.last, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
                }
            } actions: {
                VStack(alignment: .trailing, spacing: 4) {
                    let tokens = session.usage.totals.knownTokens
                    Text(tokens.map { "\(numbers.compact($0)) tokens" } ?? "Tokens unavailable")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .accessibilityLabel(tokens.map { "\(numbers.exact($0)) tokens" } ?? "Tokens unavailable")
                        .help(tokenLabel(tokens))
                    Text(requestLabel(session.usage.totals.requestCount))
                        .font(.caption).foregroundStyle(TokenlyPalette.textSecondary)
                }
            }
        }
        .disclosureGroupStyle(ProjectDisclosureStyle())
    }

    private func correctionItems(for session: ProjectSessionKey) -> [TokenlyMenuItem] {
        let correction = model.reports?.catalog.corrections[session]
        var actions: [TokenlyMenuItem] = [
            .action("Use recorded workspace", checked: correction == nil) { apply(.assign(session, nil)) },
            .action("Move to Unassigned", checked: correction == .unassigned) { apply(.assign(session, .unassigned)) }
        ]
        if !projects.isEmpty {
            actions.append(.separator)
            actions += projects.map { project in
                .action(project.name, checked: correction == .project(project.id)) { apply(.assign(session, .project(project.id))) }
            }
        }
        return actions
    }

    private func apply(_ change: ProjectAnalyticsModel.Change) {
        Task { _ = await model.apply(change, usage: usage) }
    }

    private func tokenLabel(_ value: Int64?) -> String { value.map(numbers.exact) ?? "Unavailable" }

    private func requestLabel(_ count: Int) -> String {
        count == 1 ? "1 request" : "\(count.formatted()) requests"
    }

    private func costLabel(_ totals: [String: CurrencyTotal], requests: Int) -> String {
        BillingAmount.summary(totals, requests: requests)
    }
}

private struct ProjectDisclosureStyle: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                    configuration.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    configuration.label
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: configuration.isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(TokenlyPalette.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")

            if configuration.isExpanded {
                configuration.content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
        }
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
                TokenlyMenuPicker(title: "Destination", selectedLabel: projects.first { $0.id == target }?.name ?? "Choose a project",
                                  leadingIcon: "folder", width: 220, height: 36,
                                  items: projects.filter { $0.id != project.id }.map { candidate in
                    .action(candidate.name, checked: candidate.id == target) { target = candidate.id }
                })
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
