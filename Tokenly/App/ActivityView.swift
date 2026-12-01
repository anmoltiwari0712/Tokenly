import SwiftUI

struct ActivityView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    @State private var searchText = ""
    @State private var assignmentError: String?
    @State private var selectedDay: Date? = nil
    @State private var sortKey: SessionSortKey = .recent
    @State private var sortAscending = false
    @State private var activeSessionId: ProjectSessionKey? = nil

    private enum SessionSortKey {
        case recent, tokens, responses, value
    }

    private struct SessionDay: Identifiable {
        let id: Date
        let tokens: Int64?
    }

    private var heatmapDays: [SessionDay] {
        let calendar = store.query.calendar
        let grouped = Dictionary(grouping: store.sessions) { calendar.startOfDay(for: $0.report.last) }
        let dates: [Date]
        if store.range == .all {
            dates = grouped.keys.sorted()
        } else {
            dates = (0..<store.range.overviewRange.dayCount).reversed().compactMap {
                calendar.date(byAdding: .day, value: -$0, to: store.query.today)
            }
        }
        return dates.map { date in
            let counts = grouped[date]?.compactMap { $0.totals.knownTokens }
            let tokens: Int64? = counts?.isEmpty == true ? nil : counts?.reduce(0, +) ?? 0
            return SessionDay(id: date, tokens: tokens)
        }
    }

    private var filteredSessions: [SessionEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = store.sessions.filter { session in
            if let selectedDay, !Calendar.current.isDate(session.report.last, inSameDayAs: selectedDay) { return false }
            if q.isEmpty { return true }
            return session.project.lowercased().contains(q)
                || session.model.lowercased().contains(q)
                || session.agentId.displayName.lowercased().contains(q)
        }

        if sortKey == .recent { return sortAscending ? Array(base.reversed()) : base }
        return base.sorted { a, b in
            let left: Double
            let right: Double
            switch sortKey {
            case .recent: return false
            case .tokens: (left, right) = (Double(a.totals.knownTokens ?? -1), Double(b.totals.knownTokens ?? -1))
            case .responses: (left, right) = (Double(a.responses), Double(b.responses))
            case .value: (left, right) = (a.estApiValueUsd ?? -1, b.estApiValueUsd ?? -1)
            }
            return sortAscending ? left < right : left > right
        }
    }

    private var activeSession: SessionEntry? {
        let sessions = filteredSessions
        return sessions.first { $0.id == activeSessionId } ?? sessions.first
    }

    private var activeAgentTint: Color {
        store.agentFilter?.tint(for: colorScheme) ?? TokenlyPalette.green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Header
            TokenlyHeader {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Session activity")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text(store.readStatus ?? "Explore sessions by project, model, day, or coding agent")
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }
            } actions: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        TokenlyAgentMenuPicker(selection: $store.agentFilter)
                        RangeSegmentedPicker(selection: $store.range)
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: 8) {
                        TokenlyAgentMenuPicker(selection: $store.agentFilter)
                        RangeSegmentedPicker(selection: $store.range)
                    }
                }
            }

            // Interactive 7-Day Activity Heatmap Strip
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Activity heatmap")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text(selectedDay.map { "Sessions last active on " + $0.formatted(date: .abbreviated, time: .omitted) + " · Select again to clear" }
                             ?? "Select a day to filter sessions")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Text("Fewer")
                        HStack(spacing: 3) {
                            ForEach([0.12, 0.35, 0.65, 0.95], id: \.self) { alpha in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(activeAgentTint.opacity(alpha))
                                    .frame(width: 10, height: 10)
                            }
                        }
                        Text("More tokens")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(TokenlyPalette.textMuted)
                }

                let days = heatmapDays
                let peak = max(days.compactMap(\.tokens).max() ?? 0, 1)
                TokenlyCardGrid(minimumColumnWidth: 76, maximumColumns: 7, spacing: 8) {
                    ForEach(days) { day in
                        let ratio = Double(day.tokens ?? 0) / Double(peak)
                        let isPicked = selectedDay == day.id
                        let alpha = ratio == 0 ? 0.0 : (0.16 + ratio * 0.78)

                        Button {
                            selectedDay = (selectedDay == day.id) ? nil : day.id
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(day.id.formatted(.dateTime.weekday(.abbreviated)))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                    Spacer()
                                    Text(day.id.formatted(.dateTime.month(.abbreviated).day()))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(TokenlyPalette.textMuted)
                                }

                                RoundedRectangle(cornerRadius: 3).fill(TokenlyPalette.track)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 3).fill(activeAgentTint.opacity(alpha))
                                            .tokenlyBarFill(ratio > 0 ? 1 : 0)
                                    }
                                    .frame(height: 12)
                                    .accessibilityHidden(true)

                                Text(TokenlyFormat.count(day.tokens))
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                            }
                            .padding(8)
                            .background(isPicked ? TokenlyPalette.surfaceMuted : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isPicked ? activeAgentTint : Color.clear, lineWidth: 1.5)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isPicked ? .isSelected : [])
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .tokenlyCard()

            // Search Bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textMuted)
                TextField("Find project, session, model, or agent...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        store.activitySearchSeed = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
                Text("\(filteredSessions.count) sessions")
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(TokenlyPalette.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(TokenlyPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
            )

            // Sessions Table + Side Inspector
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    sessionsTable.frame(minWidth: 780)
                    sessionInspector.frame(width: 300)
                }
                VStack(alignment: .leading, spacing: 16) {
                    sessionsTable
                    sessionInspector
                }
            }
        }
        .onAppear {
            if !store.activitySearchSeed.isEmpty {
                searchText = store.activitySearchSeed
            }
            if activeSessionId == nil {
                activeSessionId = store.sessions.first?.id
            }
        }
        .preference(key: ExportRowsPreference.self, value: .sessions(filteredSessions.map(\.id)))
        .onChange(of: store.range) { selectedDay = nil }
        .onChange(of: store.activitySearchSeed) { _, newValue in
            if !newValue.isEmpty {
                searchText = newValue
            }
        }
    }

    private var sessionsTable: some View {
        VStack(spacing: 0) {
            if filteredSessions.isEmpty {
                VStack(spacing: 12) {
                    Text(store.readStatus ?? "No sessions match these filters")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Button("Clear filters") {
                        searchText = ""
                        selectedDay = nil
                        store.agentFilter = nil
                        store.activitySearchSeed = ""
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            } else {
                // Header
                HStack(spacing: 8) {
                    Text("Project").frame(width: 116, alignment: .leading)
                    Text("Agent").frame(width: 96, alignment: .leading)
                    Text("Model").frame(maxWidth: .infinity, alignment: .leading)
                    sortHeader("Last active", key: .recent, alignment: .leading).frame(width: 126, alignment: .leading)
                    sortHeader("Tokens", key: .tokens, alignment: .trailing).frame(width: 76, alignment: .trailing)
                    sortHeader("Responses", key: .responses, alignment: .trailing).frame(width: 76, alignment: .trailing)
                    sortHeader("Est. API value", key: .value, alignment: .trailing).frame(width: 118, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(TokenlyPalette.textMuted)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().overlay(TokenlyPalette.divider)

                ForEach(Array(filteredSessions.enumerated()), id: \.element.id) { idx, session in
                    let isSelected = activeSession?.id == session.id
                    Button {
                        activeSessionId = session.id
                    } label: {
                        HStack(spacing: 8) {
                            Text(session.project)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .lineLimit(1)
                                .frame(width: 116, alignment: .leading)

                            AgentSwatchLabel(agentId: session.agentId, fontSize: 12)
                                .frame(width: 96, alignment: .leading)

                            Text(session.model)
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Text(session.lastActive)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(TokenlyPalette.textMuted)
                                .lineLimit(1)
                                .frame(width: 126, alignment: .leading)

                            Text(TokenlyFormat.count(session.totals.knownTokens))
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .frame(width: 76, alignment: .trailing)

                            Text(session.responses.formatted())
                                .font(.system(size: 12, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textSecondary)
                                .frame(width: 76, alignment: .trailing)

                            Text(TokenlyFormat.usd(session.estApiValueUsd, isPartial: session.isPartialValue))
                                .font(.system(size: 12, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .lineLimit(1)
                                .frame(width: 118, alignment: .trailing)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(isSelected ? activeAgentTint.opacity(0.12) : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < filteredSessions.count - 1 {
                        Divider().overlay(TokenlyPalette.divider)
                    }
                }
            }
        }
        .tokenlyScrollableColumns(minWidth: 800)
        .tokenlySurface()
    }

    private func sortHeader(_ title: String, key: SessionSortKey, alignment: Alignment) -> some View {
        Button {
            if sortKey == key {
                sortAscending.toggle()
            } else {
                sortKey = key
                sortAscending = false
            }
        } label: {
            HStack(spacing: 3) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(title)
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 9))
            }
            .foregroundStyle(sortKey == key ? TokenlyPalette.textPrimary : TokenlyPalette.textMuted)
        }
        .buttonStyle(.plain)
    }

    private var sessionInspector: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let session = activeSession {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Session inspector · \(session.lastActive)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textMuted)
                    Text(session.project)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("\(session.agentId.displayName) · \(session.model)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }

                Divider().overlay(TokenlyPalette.divider)

                VStack(spacing: 0) {
                    inspectorRow("Recorded tokens", value: TokenlyFormat.count(session.totals.knownTokens), highlight: false)
                    Divider().overlay(TokenlyPalette.divider)
                    inspectorRow("Responses", value: session.responses.formatted(), highlight: false)
                    Divider().overlay(TokenlyPalette.divider)
                    inspectorRow("Avg tokens / response", value: TokenlyFormat.count(session.totals.knownTokens.map { $0 / Int64(max(session.responses, 1)) }), highlight: false)
                    Divider().overlay(TokenlyPalette.divider)
                    inspectorRow("Cached input share", value: TokenlyFormat.percent(session.totals.cachePercent), highlight: true)
                    Divider().overlay(TokenlyPalette.divider)
                    inspectorRow("Est. API value", value: TokenlyFormat.usd(session.estApiValueUsd, isPartial: session.isPartialValue), highlight: false)
                }

                if store.workspace?.sessionProjects[session.id] == [.unassigned] {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("These responses count toward agent usage. Choose a project to include them in its totals.")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        if let model = store.projectModel, let usage = store.usage {
                            let projects = model.directory?.filter { $0.id != .unassigned } ?? []
                            if !projects.isEmpty {
                                TokenlyMenuPicker(title: "Assign session to project", selectedLabel: "Assign to project",
                                                  leadingIcon: "folder", height: 36, items: projects.map { project in
                                    .action(project.name) {
                                        Task {
                                            if !(await model.apply(.assign(session.id, project.id), usage: usage)) {
                                                assignmentError = model.issue ?? "Try again after the current update finishes."
                                            }
                                        }
                                    }
                                })
                                .disabled(model.isSaving)
                            } else if model.directory != nil {
                                Text("Add a project in Projects to assign this session.")
                                    .font(.caption)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alert("Couldn’t assign session", isPresented: Binding(
                        get: { assignmentError != nil }, set: { if !$0 { assignmentError = nil } }
                    )) { Button("OK") {} } message: { Text(assignmentError ?? "") }
                }
            } else {
                Text("Select any session row to inspect token density and cost attribution.")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }
        }
        .tokenlyCard()
    }

    private func inspectorRow(_ label: String, value: String, highlight: Bool) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(TokenlyPalette.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(highlight ? TokenlyPalette.green : TokenlyPalette.textPrimary)
        }
        .padding(.vertical, 9)
    }
}
