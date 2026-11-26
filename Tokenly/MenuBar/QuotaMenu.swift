import SwiftUI

struct QuotaMenu: View {
    @Environment(\.openWindow) private var openWindow

    let monitor: QuotaMonitor
    @Binding var indicator: QuotaIndicator
    @Binding var indicatorProvider: ProviderID
    let selectPage: (SidebarPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                QuotaPanel(monitor: monitor, selectedAgent: .constant(nil))
                    .padding(.trailing, 6)
            }
            .frame(height: 420)
            Divider()
            actions
        }
        .padding(14)
        .controlSize(.small)
        .frame(width: 350)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button("Dashboard", systemImage: "macwindow") { show(.overview) }
            Button("Providers", systemImage: "square.grid.2x2") { show(.providers) }
            Spacer()

            Menu {
                Picker("Indicator", selection: $indicator) {
                    ForEach(QuotaIndicator.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }

                if indicator == .provider {
                    Picker("Provider", selection: $indicatorProvider) {
                        ForEach(ProviderID.allCases, id: \.self) { provider in
                            Text(provider.quotaName).tag(provider)
                        }
                    }
                }

                Toggle("Quota alerts", isOn: Binding(
                    get: { monitor.notificationsEnabled },
                    set: { monitor.setNotificationsEnabled($0) }
                ))
                .disabled(monitor.isRequestingNotifications)
                Divider()
                Button("Settings", systemImage: "gearshape") { show(.settings) }
                Button("Quit Tokenly") { NSApp.terminate(nil) }
            } label: {
                Label("Options", systemImage: "ellipsis.circle")
            }
            .fixedSize()
        }
    }

    private func show(_ page: SidebarPage) {
        selectPage(page)
        openWindow(id: TokenlyApp.mainWindowID)
        NSApp.activate()
    }
}

enum ProviderRecordedUsage {
    case checking
    case empty
    case unreadable
    case recorded(Int)

    var label: String {
        switch self {
        case .checking: "Checking local history…"
        case .empty: "No recorded usage"
        case .unreadable: "Couldn’t check local history"
        case .recorded(let tokens): "\(tokens.formatted()) tokens recorded all time"
        }
    }

    var hasRecords: Bool {
        if case .recorded = self { return true }
        return false
    }
}

struct QuotaPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let monitor: QuotaMonitor
    var dashboard = false
    @Binding var selectedAgent: ProviderID?
    var showUsage: ((ProviderID) -> Void)? = nil
    var history: ((ProviderID) -> ProviderRecordedUsage)? = nil
    @State private var expandedProviders = Set<ProviderID>()
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
    @State private var copiedClaudeSetup = false

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let snapshot = monitor.snapshot
        let now = Date.now
        let refreshDates = [now] + snapshot.transitions(after: now)

        TimelineView(.explicit(refreshDates)) { timeline in
            let now = max(Date.now, timeline.date)
            VStack(alignment: .leading, spacing: 12) {
                header(palette: palette)
                if dashboard {
                    AgentFilterMenu(provider: $selectedAgent)
                    let agents = ProviderID.allCases.filter { selectedAgent == nil || selectedAgent == $0 }
                    let observed = agents.filter { snapshot.quota(for: $0)?.windows.isEmpty == false }
                    if !observed.isEmpty {
                        providerGrid(observed, snapshot: snapshot, now: now, palette: palette)
                    }
                    let unobserved = agents.filter { !observed.contains($0) }
                    if !unobserved.isEmpty {
                        providerGrid(unobserved, snapshot: snapshot, now: now, palette: palette)
                    }
                } else {
                    Divider()
                    ForEach(ProviderID.allCases, id: \.self) { provider in
                        quotaRow(provider, snapshot: snapshot, now: now, palette: palette)
                        if provider != ProviderID.allCases.last { Divider() }
                    }
                }
                let resets = snapshot.upcomingResets(after: now).filter { selectedAgent == nil || selectedAgent == $0.provider }
                if !resets.isEmpty {
                    Divider()
                    Label("Upcoming resets", systemImage: "clock.arrow.circlepath")
                        .font(.callout.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(resets.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            Image(systemName: entry.provider.quotaSymbol).foregroundStyle(palette.tint(for: entry.provider)).accessibilityHidden(true)
                            Text("\(entry.provider.quotaName) · \(entry.window.title)")
                            Spacer()
                            Group {
                                if entry.reset.timeIntervalSince(now) >= 86_400 {
                                    Text(entry.reset.formatted(date: .abbreviated, time: .shortened))
                                } else {
                                    Text(timerInterval: now...entry.reset, countsDown: true)
                                }
                            }
                            .monospacedDigit()
                            .accessibilityLabel("Resets \(entry.reset.formatted(date: .abbreviated, time: .shortened))")
                        }
                        .font(.caption)
                        .foregroundStyle(palette.mutedText)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func providerGrid(_ agents: [ProviderID], snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let cards = ForEach(agents, id: \.self) { provider in
            quotaRow(provider, snapshot: snapshot, now: now, palette: palette)
                .padding(16).dashboardSurface()
        }
        return ViewThatFits(in: .horizontal) {
            if agents.count > 1 {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 305), spacing: 14, alignment: .top),
                                         count: 2), spacing: 14) { cards }.frame(minWidth: 624)
            }
            VStack(spacing: 12) { cards }
        }
    }

    private func header(palette: TokenlyPalette) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                if dashboard {
                    DashboardHeading("Provider quotas", "Allowance windows, reset times, and recorded usage.")
                        .foregroundStyle(palette.primaryText)
                } else {
                    Text("Provider quotas")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                }
                if monitor.isRefreshing { Text("Checking live quotas…").font(.caption).foregroundStyle(palette.mutedText) }
            }
            Spacer()
            Button(action: monitor.refresh) {
                Label("Refresh live quotas", systemImage: "arrow.clockwise")
            }
            .disabled(monitor.isRefreshing)
        }
    }

    private func quotaRow(_ provider: ProviderID, snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let quota = snapshot.quota(for: provider)

        return VStack(alignment: .leading, spacing: 6) {
            if dashboard {
                HStack {
                    AgentGlyph(provider: provider)
                    Text(provider.quotaName).font(.headline)
                    Spacer()
                    if let quota, let window = quota.tightestWindow, quota.remaining(for: window, at: now) != nil {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(window.percentLabel).font(.system(size: 28, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.color(for: quota.status(for: window, at: now)))
                                .monospacedDigit()
                            Text("remaining").font(.caption).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    }
                }
            } else {
                HStack(spacing: 7) {
                    AgentGlyph(provider: provider)
                    Text(provider.quotaName)
                    Spacer()
                    if let quota, let window = quota.tightestWindow, quota.remaining(for: window, at: now) != nil {
                        Text(window.percentLabel + " left").monospacedDigit()
                            .foregroundStyle(palette.color(for: quota.status(for: window, at: now)))
                    }
                }.font(.callout.weight(.semibold))
            }
            if let issue = monitor.refreshIssues[provider] {
                quotaMessage(issue, symbol: "exclamationmark.circle", palette: palette)
            }
            if let quota, !quota.windows.isEmpty {
                Text("Observed \(quota.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(palette.mutedText)
                if dashboard, let main = quota.tightestWindow {
                    quotaWindow(main, quota: quota, now: now, palette: palette)
                        .padding(.vertical, 5)
                    let others = quota.windows.filter { $0.id != main.id }
                    if !others.isEmpty {
                        DisclosureGroup("Other quota windows (\(others.count))", isExpanded: Binding(
                            get: { expandedProviders.contains(provider) },
                            set: { if $0 { expandedProviders.insert(provider) } else { expandedProviders.remove(provider) } }
                        )) {
                            ForEach(others) { window in
                                quotaWindow(window, quota: quota, now: now, palette: palette).padding(.top, 6)
                            }
                        }.font(.callout)
                    }
                } else {
                    ForEach(quota.windows) { window in
                        quotaWindow(window, quota: quota, now: now, palette: palette)
                    }
                }
            } else if monitor.refreshIssues[provider] == nil {
                quotaMessage(unavailableMessage(for: provider), symbol: "minus.circle", palette: palette)
            }

            if let recorded = history?(provider) {
                if dashboard { Divider().padding(.vertical, 3) }
                ViewThatFits(in: .horizontal) {
                    HStack {
                        historyLabel(recorded, palette: palette)
                        Spacer(minLength: 10)
                        quotaLink(for: provider)
                        usageButton(provider, recorded: recorded)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        historyLabel(recorded, palette: palette)
                        HStack {
                            quotaLink(for: provider)
                            usageButton(provider, recorded: recorded)
                        }
                    }
                }
                .font(.caption)
                if provider == .claudeCode, quota == nil {
                    Button(copiedClaudeSetup ? "Setup copied" : "Copy Claude Code setup", action: copyClaudeSetup)
                        .font(.caption)
                        .help("Add the copied statusLine entry to Claude Code’s user settings.")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func unavailableMessage(for provider: ProviderID) -> String {
        switch provider {
        case .codex, .antigravity:
            monitor.isRefreshing ? "Checking live quota…" : "No quota windows reported"
        case .claudeCode:
            "Waiting for quota from a Claude Code status line"
        case .geminiCLI:
            "Check supported account limits with /stats model"
        }
    }

    private func copyClaudeSetup() {
        guard let executable = Bundle.main.executableURL else { return }
        let escaped = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        let settings = ["statusLine": ["type": "command", "command": "'\(escaped)' --capture-claude-quota"]]
        guard let bytes = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: bytes, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        copiedClaudeSetup = NSPasteboard.general.setString(text, forType: .string)
    }

    private func historyLabel(_ recorded: ProviderRecordedUsage, palette: TokenlyPalette) -> some View {
        let label: String = if case .recorded(let tokens) = recorded {
            numbers.compact(Int64(tokens)) + " lifetime tokens"
        } else { recorded.label }
        return Label(label, systemImage: "clock.arrow.circlepath")
            .foregroundStyle(palette.mutedText)
            .help(recorded.label).monospacedDigit()
    }

    @ViewBuilder
    private func usageButton(_ provider: ProviderID, recorded: ProviderRecordedUsage) -> some View {
        if recorded.hasRecords, let showUsage {
            Button("View usage") { showUsage(provider) }
                .accessibilityLabel("View recorded \(provider.quotaName) usage")
        }
    }

    @ViewBuilder
    private func quotaLink(for provider: ProviderID) -> some View {
        if let guide = quotaGuide(for: provider), let url = URL(string: guide.url) {
            Link(guide.title, destination: url)
                .accessibilityLabel("\(provider.quotaName) quota guide, \(guide.title)")
        }
    }

    private func quotaGuide(for provider: ProviderID) -> (title: String, url: String)? {
        switch provider {
        case .codex: nil
        case .claudeCode: ("Status line setup", "https://code.claude.com/docs/en/statusline#manually-configure-a-status-line")
        case .antigravity: ("Quota in model picker", "https://antigravity.google/docs/models#select-a-model")
        case .geminiCLI: ("Quota via /stats model", "https://geminicli.com/docs/resources/quota-and-pricing/#check-usage-and-limits")
        }
    }

    private func quotaMessage(_ message: String, symbol: String, palette: TokenlyPalette) -> some View {
        Label(message, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(palette.mutedText)
    }

    private func quotaWindow(_ window: QuotaWindow, quota: ProviderQuota, now: Date, palette: TokenlyPalette) -> some View {
        let status = quota.status(for: window, at: now)
        let remaining = quota.remaining(for: window, at: now)

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(window.title)
                Spacer()
                if remaining != nil, !dashboard || quota.tightestWindow?.id != window.id {
                    Text("\(window.percentLabel) remaining")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }
            if let remaining {
                ShareMeter(fraction: remaining / 100, tint: palette.color(for: status),
                           height: dashboard ? 7 : 4)
                if dashboard {
                    HStack {
                        Text(((100 - remaining) / 100).formatted(.percent.precision(.fractionLength(0...2))) + " consumed")
                        Spacer()
                        if let reset = window.resetsAt {
                            Text("Resets \(reset.formatted(.relative(presentation: .named)))")
                                .help(reset.formatted(date: .abbreviated, time: .shortened))
                        }
                    }.font(.caption2).monospacedDigit()
                }
            }
            HStack {
                statusLabel(status, palette: palette)
                Spacer()
                if window.resetsAt == nil, remaining != nil {
                    Text("Reset unavailable")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(palette.mutedText)
        .accessibilityElement(children: .combine)
    }

    private func statusLabel(_ status: QuotaStatus, palette: TokenlyPalette) -> some View {
        Label(status.rawValue, systemImage: status.symbol)
            .labelStyle(StatusLabelStyle(tint: palette.color(for: status)))
            .font(.caption)
            .foregroundStyle(palette.mutedText)
    }


}

private struct StatusLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}
