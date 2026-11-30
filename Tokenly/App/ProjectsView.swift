import SwiftUI

struct ProjectsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    @State private var searchText = ""
    @State private var agentFilter: TokenlyAgentId? = nil
    @State private var viewMode: ProjectViewMode = .cards
    @State private var hideUnavailable = false

    private enum ProjectViewMode: String, CaseIterable {
        case cards = "Cards"
        case table = "Table"
    }

    private var filteredProjects: [ProjectDirectoryEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.projects.filter { project in
            if let agentFilter, !project.activity.providers.contains(agentFilter.providerID) { return false }
            if hideUnavailable && project.activity.totals.knownTokens == nil { return false }
            if q.isEmpty { return true }
            return project.name.lowercased().contains(q)
                || project.activity.providers.contains { TokenlyAgentId($0).displayName.lowercased().contains(q) }
        }
    }

    private var recordedCount: Int {
        store.projects.filter { $0.activity.totals.knownTokens != nil }.count
    }

    private var totalRecordedM: Double {
        store.projects.reduce(0) { $0 + (Double($1.activity.totals.knownTokens ?? 0) / 1_000_000) }
    }

    var body: some View {
        if let model = store.projectModel, let usage = store.usage, model.selection != nil {
            ProjectsDashboard(model: model, usage: usage, embedded: true)
        } else {
            directory.preference(key: ExportRowsPreference.self, value: .projects(filteredProjects.map(\.id)))
        }
    }

    private var directory: some View {
        VStack(alignment: .leading, spacing: 24) {
            TokenlyHeader {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Project directory")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    if store.projectModel?.directory != nil {
                        Text("Workspaces ordered by most recent activity · \(recordedCount) of \(store.projects.count) projects with recorded counts (\(TokenlyFormat.volume(totalRecordedM)) attributed)")
                            .font(.system(size: 13))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    } else {
                        Text("Workspaces ordered by most recent activity")
                            .font(.system(size: 13))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                }
            } actions: {
                refreshButton
            }

            if let issue = store.projectModel?.issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .foregroundStyle(TokenlyPalette.textSecondary)
            } else if let providers = store.usage?.projectRefreshIssue {
                Label("Couldn’t check local usage for \(providers).", systemImage: "exclamationmark.circle")
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            TokenlyHeader {
                projectSearch.frame(minWidth: 165)
            } actions: {
                projectControls
            }

            if store.projectModel?.directory == nil && store.projectModel?.issue == nil {
                ProgressView("Loading project usage…")
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else if store.projectModel?.directory != nil && filteredProjects.isEmpty {
                VStack(spacing: 12) {
                    Text(store.projects.isEmpty ? "No project activity recorded yet" : "No projects match your current filter")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    if !store.projects.isEmpty {
                        Button("Reset filters") {
                            searchText = ""
                            agentFilter = nil
                            hideUnavailable = false
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .tokenlySurface()
            } else if !filteredProjects.isEmpty && viewMode == .cards {
                TokenlyCardGrid(minimumColumnWidth: 245, maximumColumns: 3, spacing: 16) {
                    ForEach(filteredProjects) { project in
                        projectCard(project)
                    }
                }
            } else if !filteredProjects.isEmpty {
                projectsTable
            }

            if let unassigned = store.projectModel?.directory?.first(where: { $0.id == .unassigned }),
               agentFilter.map({ unassigned.activity.providers.contains($0.providerID) }) ?? true {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Activity without a project")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text(agents(for: unassigned).map(\.displayName).joined(separator: ", "))
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    Text(tokenLabel(unassigned.activity.totals.knownTokens))
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.amber)
                    Button("Inspect unassigned") { store.projectModel?.open(.unassigned) }
                }
                .tokenlyCard(padding: 18)
            }
        }
    }

    private var refreshButton: some View {
        let refreshing = store.usage?.isRefreshingProjects == true
        return Button(action: store.refreshProjects) {
            HStack(spacing: 6) {
                if refreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
                Text(refreshing ? "Refreshing…" : "Refresh projects")
            }
        }
        .controlSize(.regular)
        .fixedSize()
        .disabled(refreshing || store.usage?.isClearingHistory != false)
        .help("Check local usage and update project attribution")
    }

    private var projectSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textMuted)
            TextField("Find a project...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(TokenlyPalette.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 420)
        .background(TokenlyPalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
        )
    }

    private var projectControls: some View {
        HStack(spacing: 10) {
            TokenlyAgentMenuPicker(selection: $agentFilter)
                .help("Find projects used with this agent. Totals include all agents.")

            Toggle("Hide unavailable", isOn: $hideUnavailable)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)

            HStack(spacing: 2) {
                ForEach(ProjectViewMode.allCases, id: \.self) { mode in
                    Button {
                        viewMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(viewMode == mode ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(viewMode == mode ? TokenlyPalette.segmentedActive : Color.clear)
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
        }.fixedSize()
    }

    private func agents(for project: ProjectDirectoryEntry) -> [TokenlyAgentId] {
        TokenlyAgentId.allCases.filter { project.activity.providers.contains($0.providerID) }
    }

    @ViewBuilder private func agentLabels(_ ids: [TokenlyAgentId]) -> some View {
        if ids.isEmpty {
            Text("No agent activity").font(.caption).foregroundStyle(TokenlyPalette.textMuted)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    ForEach(ids) { AgentSwatchLabel(agentId: $0, fontSize: 12) }
                }.fixedSize()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ids) { AgentSwatchLabel(agentId: $0, fontSize: 12) }
                }
            }
        }
    }

    private func tokenLabel(_ tokens: Int64?) -> String {
        tokens.map { TokenlyFormat.volume(Double($0) / 1_000_000) } ?? "Unavailable"
    }

    private func estimatedValue(_ totals: UsageTotals) -> String {
        let usd = totals.estimatedCosts["USD"]
        let amount = usd.map { NSDecimalNumber(decimal: $0.amount).doubleValue }
        return TokenlyFormat.usd(amount, isPartial: (usd?.recordedRequests ?? 0) < totals.requestCount)
    }

    private func projectCard(_ project: ProjectDirectoryEntry) -> some View {
        let activity = project.activity
        let totals = activity.totals
        let ids = agents(for: project)
        let swatch = ids.count == 1 ? ids.first?.tint(for: colorScheme) ?? TokenlyPalette.textMuted : TokenlyPalette.textSecondary
        let isAvailable = totals.knownTokens != nil
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let recent = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .map { activity.dailyTotals[$0]?.knownTokens ?? 0 }
        let recentTotal = recent.reduce(0, +)
        let recentPeak = recent.max() ?? 0

        return Button {
            store.projectModel?.open(project.id)
        } label: {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        Text(project.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        HStack(spacing: 3) {
                            Text(project.activity.lastActivity?.formatted(date: .abbreviated, time: .omitted) ?? "Unavailable")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(TokenlyPalette.textMuted)
                    }

                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Recorded tokens")
                                .font(.system(size: 11))
                                .foregroundStyle(TokenlyPalette.textMuted)
                            let value = tokenLabel(totals.knownTokens)
                            Text(value).tokenlyMetricTransition(value).lineLimit(1).minimumScaleFactor(0.72)
                                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(isAvailable ? TokenlyPalette.textPrimary : TokenlyPalette.textMuted)
                        }

                        Spacer()

                        if recentPeak > 0 {
                            HStack(alignment: .bottom, spacing: 3) {
                                ForEach(Array(recent.enumerated()), id: \.offset) { _, val in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(val > 0 ? swatch.opacity(0.85) : TokenlyPalette.track)
                                        .frame(width: 5, height: 28)
                                        .tokenlyBarFill(Double(val) / Double(recentPeak), anchor: .bottom)
                                }
                            }
                            .frame(height: 28, alignment: .bottom)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        if isAvailable {
                            Text("\(tokenLabel(totals.knownInputTokens)) in · \(tokenLabel(totals.output.value)) out")
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            Text("Est. API value · \(estimatedValue(totals))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        } else {
                            Text("No token counts recorded")
                                .font(.system(size: 11.5))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                    }
                }
                .padding(18)

                Spacer(minLength: 0)
                Divider().overlay(TokenlyPalette.divider)

                HStack {
                    agentLabels(ids)
                    Spacer()
                    if recentTotal > 0 {
                        Text("\(tokenLabel(recentTotal)) (7d)")
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(swatch)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tokenlySurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var projectsTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                Text("Agents").frame(width: 160, alignment: .leading)
                Text("Last Active").frame(width: 110, alignment: .leading)
                Text("Recorded Tokens").frame(width: 120, alignment: .trailing)
                Text("Input / Output").frame(width: 140, alignment: .trailing)
                Text("Est. API Value").frame(width: 140, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(TokenlyPalette.textMuted)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            Divider().overlay(TokenlyPalette.divider)

            ForEach(Array(filteredProjects.enumerated()), id: \.element.id) { idx, project in
                let totals = project.activity.totals
                Button {
                    store.projectModel?.open(project.id)
                } label: {
                    HStack {
                        Text(project.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        agentLabels(agents(for: project))
                            .frame(width: 160, alignment: .leading)

                        Text(project.activity.lastActivity?.formatted(date: .abbreviated, time: .omitted) ?? "Unavailable")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                            .frame(width: 110, alignment: .leading)

                        Text(tokenLabel(totals.knownTokens))
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(width: 120, alignment: .trailing)

                        let input = totals.knownInputTokens.map { tokenLabel($0) } ?? "—"
                        let output = totals.output.value.map { tokenLabel($0) } ?? "—"
                        Text("\(input) / \(output)")
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textSecondary)
                            .frame(width: 140, alignment: .trailing)

                        Text(estimatedValue(totals))
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(width: 140, alignment: .trailing)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if idx < filteredProjects.count - 1 {
                    Divider().overlay(TokenlyPalette.divider)
                }
            }
        }
        .tokenlyScrollableColumns(minWidth: 940)
        .tokenlySurface()
    }
}
