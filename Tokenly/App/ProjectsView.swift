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

    private var filteredProjects: [ProjectEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.projects.filter { project in
            if let agentFilter, project.agentId != agentFilter { return false }
            if hideUnavailable && project.recordedTokensM == nil { return false }
            if q.isEmpty { return true }
            return project.name.lowercased().contains(q)
                || project.agentId.displayName.lowercased().contains(q)
        }
    }

    private var recordedCount: Int {
        store.projects.filter { $0.recordedTokensM != nil }.count
    }

    private var totalRecordedM: Double {
        store.projects.reduce(0) { $0 + ($1.recordedTokensM ?? 0) }
    }

    private let cardColumns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Header
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Project directory")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("Workspaces ordered by most recent activity · \(recordedCount) of \(store.projects.count) projects with recorded counts (\(TokenlyFormat.volume(totalRecordedM)) attributed)")
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }

                Spacer()

                Toggle("Hide unavailable", isOn: $hideUnavailable)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            // Search + Agent Picker + Cards/Table Switcher
            HStack(spacing: 12) {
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

                Spacer()

                Picker("Agent", selection: $agentFilter) {
                    Text("Any agent").tag(TokenlyAgentId?.none)
                    Text("Codex").tag(TokenlyAgentId?.some(.codex))
                    Text("Antigravity").tag(TokenlyAgentId?.some(.antigravity))
                    Text("Gemini CLI").tag(TokenlyAgentId?.some(.geminiCli))
                }
                .labelsHidden()
                .frame(width: 136)

                HStack(spacing: 2) {
                    ForEach(ProjectViewMode.allCases, id: \.self) { mode in
                        Button {
                            viewMode = mode
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(viewMode == mode ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(viewMode == mode ? TokenlyPalette.segmentedActive : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(TokenlyPalette.segmentedBg)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                )
            }

            // Content
            if filteredProjects.isEmpty {
                VStack(spacing: 12) {
                    Text("No projects match your current filter")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Button("Reset filters") {
                        searchText = ""
                        agentFilter = nil
                        hideUnavailable = false
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .tokenlySurface()
            } else if viewMode == .cards {
                LazyVGrid(columns: cardColumns, spacing: 16) {
                    ForEach(filteredProjects) { project in
                        projectCard(project)
                    }
                }
            } else {
                projectsTable
            }

            // Activity Without a Project Footer Strip
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Activity without a project")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("5 Antigravity sessions recorded outside a tracked workspace folder · $30.2542 USD est. value")
                        .font(.system(size: 12))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }

                Spacer()

                HStack(spacing: 16) {
                    Text("253.76M")
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.amber)

                    Button("Inspect unassigned") {
                        store.inspectProjectActivity("Unassigned")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(TokenlyPalette.surfaceMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                    )
                }
            }
            .tokenlyCard(padding: 18)
        }
    }

    private func projectCard(_ project: ProjectEntry) -> some View {
        let swatch = project.agentId.tint(for: colorScheme)
        let isAvailable = project.recordedTokensM != nil

        return Button {
            store.inspectProjectActivity(project.name)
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
                            Text(project.lastActive)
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
                            Text(project.recordedTokensM.map(TokenlyFormat.volume) ?? "Unavailable")
                                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(isAvailable ? TokenlyPalette.textPrimary : TokenlyPalette.textMuted)
                        }

                        Spacer()

                        if !project.sparkBars.isEmpty {
                            HStack(alignment: .bottom, spacing: 3) {
                                ForEach(Array(project.sparkBars.enumerated()), id: \.offset) { _, val in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(val > 0 ? swatch.opacity(0.85) : TokenlyPalette.track)
                                        .frame(width: 5, height: max(2, CGFloat(val / 100.0) * 28))
                                }
                            }
                            .frame(height: 28, alignment: .bottom)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        if let inM = project.inputTokensM, let outK = project.outputTokensK {
                            Text("\(String(format: "%.2f", inM))M in · \(String(format: "%.2f", outK))K out")
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            Text("Est. API value · \(TokenlyFormat.usd(project.estApiValueUsd, isPartial: project.isPartialValue))")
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

                Divider().overlay(TokenlyPalette.divider)

                HStack {
                    AgentSwatchLabel(agentId: project.agentId, fontSize: 12)
                    Spacer()
                    if project.recent7dTokensM > 0 {
                        Text("\(TokenlyFormat.volume(project.recent7dTokensM)) (7d)")
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.green)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            .tokenlySurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var projectsTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                Text("Primary Agent").frame(width: 120, alignment: .leading)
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
                Button {
                    store.inspectProjectActivity(project.name)
                } label: {
                    HStack {
                        Text(project.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        AgentSwatchLabel(agentId: project.agentId, fontSize: 12)
                            .frame(width: 120, alignment: .leading)

                        Text(project.lastActive)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                            .frame(width: 110, alignment: .leading)

                        Text(project.recordedTokensM.map(TokenlyFormat.volume) ?? "Unavailable")
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(width: 120, alignment: .trailing)

                        Text(project.inputTokensM != nil
                             ? "\(String(format: "%.2f", project.inputTokensM!))M / \(String(format: "%.1f", project.outputTokensK ?? 0))K"
                             : "—")
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textSecondary)
                            .frame(width: 140, alignment: .trailing)

                        Text(TokenlyFormat.usd(project.estApiValueUsd, isPartial: project.isPartialValue))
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
        .tokenlySurface()
    }
}
