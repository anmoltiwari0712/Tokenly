import SwiftUI

struct QuotaMenu: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    let monitor: QuotaMonitor
    var wakeController: AgentWakeController? = nil
    @Binding var indicator: QuotaIndicator
    @Binding var indicatorProvider: ProviderID
    let selectPage: (SidebarPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            commandHeader

            VStack(spacing: 7) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    CompactProviderMeterRow(
                        provider: provider,
                        quota: monitor.snapshot.quota(for: provider),
                        now: monitor.indicatorDate,
                        tint: TokenlyAgentId(rawValue: provider.rawValue)?.tint(for: colorScheme) ?? Color.accentColor
                    )
                }
            }

            if let wake = wakeController, !wake.listeningPorts.isEmpty {
                DevPortsStripView(wakeController: wake)
            }

            Divider()
            actions
        }
        .padding(14)
        .controlSize(.small)
        .frame(width: 332)
    }

    @ViewBuilder
    private var commandHeader: some View {
        if let wake = wakeController {
            HStack(spacing: 8) {
                Button {
                    if wake.mode == .off {
                        wake.enableSmartAuto()
                    } else {
                        wake.turnOff()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: wake.isAssertionHeld ? "bolt.fill" : "cup.and.saucer")
                            .foregroundStyle(wake.isAssertionHeld ? Color.green : Color.secondary)
                        Text(wake.isAssertionHeld ? "Keep-Awake: Active" : (wake.mode == .off ? "Keep-Awake: Off" : "Keep-Awake: Auto"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        (wake.isAssertionHeld ? Color.green.opacity(0.14) : Color.secondary.opacity(0.1)),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                if !wake.activeProcesses.isEmpty {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text(wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Menu("Timer") {
                        Button("Auto when agents run") { wake.enableSmartAuto() }
                        Divider()
                        Button("30 minutes") { wake.enableManual(durationMinutes: 30) }
                        Button("1 hour") { wake.enableManual(durationMinutes: 60) }
                        Button("2 hours") { wake.enableManual(durationMinutes: 120) }
                        Button("Until turned off") { wake.enableManual(durationMinutes: nil) }
                        if wake.mode != .off {
                            Divider()
                            Button("Turn Off") { wake.turnOff() }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
        }

        if let nudge = monitor.topFocusNudge {
            Button {
                show(.providers)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nudge.headline)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(nudge.provider.quotaName) · \(Int(nudge.remainingPercent.rounded()))% remaining")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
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
    @Environment(\.referenceDashboard) private var referenceDashboard
    let monitor: QuotaMonitor
    var dashboard = false
    @Binding var selectedAgent: ProviderID?
    var showUsage: ((ProviderID) -> Void)? = nil
    var history: ((ProviderID) -> ProviderRecordedUsage)? = nil
    @State private var expandedProviders = Set<ProviderID>()
    @AppStorage("dashboardNumberFormat") private var numbers: DashboardNumberFormat = .international
    @State private var copiedClaudeSetup = false

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme, referenceDashboard: referenceDashboard)
        let snapshot = monitor.snapshot
        let now = Date.now
        let refreshDates = [now] + snapshot.transitions(after: now)

        TimelineView(.explicit(refreshDates)) { timeline in
            let now = max(Date.now, timeline.date)
            VStack(alignment: .leading, spacing: 12) {
                header(palette: palette)
                if dashboard {
                    let agents = ProviderID.allCases.filter { selectedAgent == nil || selectedAgent == $0 }
                    let observed = agents.filter { snapshot.quota(for: $0)?.windows.isEmpty == false }
                    providerGrid(observed + agents.filter { !observed.contains($0) },
                                 snapshot: snapshot, now: now, palette: palette)
                } else {
                    Divider()
                    ForEach(ProviderID.allCases, id: \.self) { provider in
                        quotaRow(provider, snapshot: snapshot, now: now, palette: palette)
                        if provider != ProviderID.allCases.last { Divider() }
                    }
                }
                let resets = snapshot.upcomingResets(after: now).filter { selectedAgent == nil || selectedAgent == $0.provider }
                if !resets.isEmpty || dashboard {
                    if dashboard {
                        resetLedger(resets, now: now, palette: palette).dashboardSurface()
                    } else if !resets.isEmpty {
                        Divider()
                        Label("Upcoming resets", systemImage: "clock.arrow.circlepath")
                            .font(.callout.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        resetRows(resets, now: now, palette: palette)
                    }
                }
            }
        }
    }

    private typealias Reset = (provider: ProviderID, window: QuotaWindow, reset: Date)

    private func resetLedger(_ resets: [Reset], now: Date, palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Upcoming quota resets")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text("Reported quota replenishment windows")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
                Spacer()
                Text("\(resets.count.formatted()) windows")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.mutedText)
            }.padding(16)
            Divider()
            if resets.isEmpty {
                Text("No upcoming resets reported for this selection.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.mutedText).padding(16)
            } else {
                resetRows(resets, now: now, palette: palette)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resetRows(_ resets: [Reset], now: Date, palette: TokenlyPalette) -> some View {
        ForEach(Array(resets.enumerated()), id: \.offset) { index, entry in
            if dashboard, index > 0 { Divider() }
            HStack(spacing: 7) {
                if dashboard {
                    DashboardSwatch(color: palette.tint(for: entry.provider))
                } else {
                    Image(systemName: entry.provider.quotaSymbol)
                        .foregroundStyle(palette.tint(for: entry.provider)).accessibilityHidden(true)
                }
                Text(entry.provider.quotaName).fontWeight(dashboard ? .semibold : .regular)
                Text("· " + entry.window.title).foregroundStyle(palette.mutedText)
                Spacer(minLength: 6)
                resetTime(entry.reset, now: now)
                    .monospacedDigit()
                    .foregroundStyle(dashboard && entry.reset.timeIntervalSince(now) < 86_400
                                     ? palette.tint(for: .antigravity) : palette.mutedText)
            }
            .font(.caption)
            .padding(.horizontal, dashboard ? 15 : 0)
            .padding(.vertical, dashboard ? 10 : 0)
            .accessibilityElement(children: .combine)
        }
    }

    private func resetTime(_ date: Date, now: Date) -> some View {
        Group {
            if date.timeIntervalSince(now) >= 86_400 {
                Text(date.formatted(date: .abbreviated, time: .shortened))
            } else {
                Text(timerInterval: now...date, countsDown: true)
            }
        }.accessibilityLabel("Resets " + date.formatted(date: .abbreviated, time: .shortened))
    }

    private func providerGrid(_ agents: [ProviderID], snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let cards = ForEach(agents, id: \.self) { provider in
            providerCard(provider, quota: snapshot.quota(for: provider), now: now, palette: palette)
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
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                heading(palette: palette).fixedSize()
                Spacer(minLength: 3)
                headerActions
            }
            VStack(alignment: .leading, spacing: 10) {
                heading(palette: palette)
                headerActions
            }
        }
    }

    private func heading(palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if dashboard {
                DashboardHeading("Provider quotas",
                                 "Allowance windows, live reset timers, and lifetime recorded usage · Last sync \(monitor.indicatorDate.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("Provider quotas").font(.headline).accessibilityAddTraits(.isHeader)
            }
            if monitor.isRefreshing {
                Text("Checking live quotas…").font(.caption).foregroundStyle(palette.mutedText)
            }
        }
    }

    private var headerActions: some View {
        HStack(spacing: 9) {
            if dashboard { AgentFilterMenu(provider: $selectedAgent) }
            Button(action: monitor.refresh) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .rotationEffect(.degrees(monitor.isRefreshing ? 360 : 0))
                        .animation(monitor.isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: monitor.isRefreshing)
                    Text("Refresh live quotas")
                }
            }
            .disabled(monitor.isRefreshing)
        }.fixedSize()
    }

    private func providerCard(_ provider: ProviderID, quota: ProviderQuota?, now: Date, palette: TokenlyPalette) -> some View {
        let primary = quota?.tightestWindow
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            DashboardSwatch(color: palette.tint(for: provider), size: 12)
                            Text(provider.quotaName).font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                        }
                        if let quota, primary != nil {
                            Text("Observed " + quota.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 12)).foregroundStyle(palette.mutedText)
                        } else if monitor.refreshIssues[provider] == nil {
                            Text(unavailableMessage(for: provider))
                                .font(.system(size: 12)).foregroundStyle(palette.mutedText)
                        }
                    }
                    Spacer(minLength: 5)
                    if let quota, let primary, quota.remaining(for: primary, at: now) != nil {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(primary.percentLabel)
                                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                            Text("remaining").font(.system(size: 11.5)).foregroundStyle(palette.mutedText)
                        }.fixedSize().accessibilityElement(children: .combine)
                    } else {
                        Text(provider == .claudeCode && primary == nil ? "Setup needed" :
                             provider == .geminiCLI && primary == nil ? "CLI check" : (quota?.status(for: primary, at: now).rawValue ?? "Unavailable"))
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(palette.mutedText)
                    }
                }
                if let issue = monitor.refreshIssues[provider] {
                    quotaMessage(issue, symbol: "exclamationmark.circle", palette: palette)
                }
                if let quota, let primary {
                    allowance(primary, quota: quota, now: now, isPrimary: true, palette: palette)
                    let others = quota.windows.filter { $0.id != primary.id }
                    if !others.isEmpty {
                        Divider()
                        DisclosureGroup(isExpanded: Binding(
                            get: { expandedProviders.contains(provider) },
                            set: { if $0 { expandedProviders.insert(provider) } else { expandedProviders.remove(provider) } }
                        )) {
                            VStack(spacing: 10) {
                                ForEach(others) { window in
                                    allowance(window, quota: quota, now: now, isPrimary: false, palette: palette)
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            Text("Other quota windows (\(others.count))")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                        }
                    }
                }
                if provider == .claudeCode, quota == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Add Tokenly to your Claude Code statusLine in user settings:")
                            .font(.system(size: 12)).foregroundStyle(palette.mutedText)
                        Text("\"statusLine\": { \"type\": \"command\", \"command\": \"tokenly --capture-claude-quota\" }")
                            .font(.system(size: 11, design: .monospaced))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6))
                            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(palette.border, lineWidth: 1) }
                        Button(copiedClaudeSetup ? "Setup copied" : "Copy setup command", action: copyClaudeSetup)
                            .font(.system(size: 12, weight: .medium))
                    }
                }
            }.padding(16)
            if let recorded = history?(provider) {
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack {
                        historyLabel(recorded, palette: palette)
                        Spacer(minLength: 8)
                        quotaLink(for: provider)
                        usageButton(provider, recorded: recorded)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        historyLabel(recorded, palette: palette)
                        HStack { quotaLink(for: provider); usageButton(provider, recorded: recorded) }
                    }
                }.font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 10)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).dashboardSurface()
            .accessibilityElement(children: .contain)
    }

    private func allowance(_ window: QuotaWindow, quota: ProviderQuota, now: Date,
                           isPrimary: Bool, palette: TokenlyPalette) -> some View {
        let status = quota.status(for: window, at: now)
        let remaining = quota.remaining(for: window, at: now)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(window.title).font(.system(size: isPrimary ? 12.5 : 12, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                Spacer(minLength: 5)
                if let remaining {
                    Text(isPrimary ? ((100 - remaining) / 100).formatted(.percent.precision(.fractionLength(0...2))) + " consumed"
                         : window.percentLabel + " left")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.mutedText)
                }
            }
            if let remaining {
                ShareMeter(fraction: remaining / 100,
                           tint: status == .healthy ? palette.tint(for: quota.id) : palette.color(for: status),
                           height: isPrimary ? 8 : 5)
            }
            HStack {
                statusLabel(status, palette: palette)
                Spacer()
                if remaining != nil {
                    if let reset = window.resetsAt, reset > now {
                        resetTime(reset, now: now)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.mutedText)
                    } else {
                        Text("Reset unavailable")
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.mutedText)
                    }
                }
            }
        }.accessibilityElement(children: .combine)
    }

    private func quotaRow(_ provider: ProviderID, snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let quota = snapshot.quota(for: provider)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                AgentGlyph(provider: provider)
                Text(provider.quotaName)
                Spacer()
                if let quota, let window = quota.tightestWindow, quota.remaining(for: window, at: now) != nil {
                    Text(window.percentLabel + " left").monospacedDigit()
                        .foregroundStyle(palette.color(for: quota.status(for: window, at: now)))
                }
            }.font(.callout.weight(.semibold))
            if let issue = monitor.refreshIssues[provider] {
                quotaMessage(issue, symbol: "exclamationmark.circle", palette: palette)
            }
            if let quota, !quota.windows.isEmpty {
                Text("Observed \(quota.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2).monospacedDigit().foregroundStyle(palette.mutedText)
                ForEach(quota.windows) { window in
                    quotaWindow(window, quota: quota, now: now, palette: palette)
                }
            } else if monitor.refreshIssues[provider] == nil {
                quotaMessage(unavailableMessage(for: provider), symbol: "minus.circle", palette: palette)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .contain)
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
        guard let text = ClaudeQuotaCapture.setupJSON() else { return }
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
            Button("View usage") { showUsage(provider) }.buttonStyle(.link)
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
                if remaining != nil {
                    Text("\(window.percentLabel) remaining")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }
            if let remaining {
                ShareMeter(fraction: remaining / 100, tint: palette.color(for: status),
                           height: 4)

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
