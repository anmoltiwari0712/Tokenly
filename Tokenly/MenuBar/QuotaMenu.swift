import SwiftUI

struct QuotaMenu: View {
    @Environment(\.openWindow) private var openWindow

    let monitor: QuotaMonitor
    @Binding var indicator: QuotaIndicator
    @Binding var indicatorProvider: ProviderID
    let selectPage: (SidebarPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuotaPanel(monitor: monitor)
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
    var showUsage: ((ProviderID) -> Void)? = nil
    var history: ((ProviderID) -> ProviderRecordedUsage)? = nil

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let snapshot = monitor.snapshot
        let now = Date.now
        let refreshDates = [now] + snapshot.transitions(after: now)

        TimelineView(.explicit(refreshDates)) { timeline in
            let now = max(Date.now, timeline.date)
            VStack(alignment: .leading, spacing: 12) {
                header(snapshot, now: now, palette: palette)
                Divider()
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    quotaRow(provider, snapshot: snapshot, now: now, palette: palette)
                    if provider != ProviderID.allCases.last { Divider() }
                }
                let resets = snapshot.upcomingResets(after: now)
                if !resets.isEmpty {
                    Divider()
                    Text("Upcoming resets")
                        .font(.callout.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(resets.enumerated()), id: \.offset) { _, entry in
                        HStack {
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

    private func header(_ snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Provider quotas")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                if let updated = snapshot.updatedAt {
                    let stale = snapshot.staleAt.map { $0 <= now } ?? false
                    Text("Codex \(stale ? "last seen" : "updated") \(updated.formatted(date: .abbreviated, time: .shortened))")
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(palette.mutedText)
            Spacer()
            Button(action: monitor.refresh) {
                Label("Refresh Codex quota", systemImage: "arrow.clockwise")
            }
            .disabled(monitor.isRefreshing)
        }
    }

    private func quotaRow(_ provider: ProviderID, snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let windows = snapshot.quota(for: provider)?.windows ?? []

        return VStack(alignment: .leading, spacing: 6) {
            Label(provider.quotaName, systemImage: provider.quotaSymbol)
                .font(.callout.weight(.semibold))
            if provider == .codex {
                if monitor.isRefreshing {
                    quotaMessage("Checking live quota…", symbol: "arrow.clockwise", palette: palette)
                } else if monitor.refreshFailed {
                    quotaMessage("Live quota refresh failed", symbol: "exclamationmark.circle", palette: palette)
                } else if windows.isEmpty {
                    quotaMessage("Live quota unavailable", symbol: "minus.circle", palette: palette)
                }
            } else {
                quotaMessage("Live quota unavailable in Tokenly", symbol: "minus.circle", palette: palette)
            }
            ForEach(windows) { window in
                quotaWindow(window, snapshot: snapshot, now: now, palette: palette)
            }

            if let recorded = history?(provider) {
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func historyLabel(_ recorded: ProviderRecordedUsage, palette: TokenlyPalette) -> some View {
        Label(recorded.label, systemImage: "clock.arrow.circlepath")
            .foregroundStyle(palette.mutedText)
            .monospacedDigit()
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
        case .claudeCode: ("Quota via /usage", "https://code.claude.com/docs/en/commands")
        case .antigravity: ("Quota in model picker", "https://antigravity.google/docs/models#select-a-model")
        case .geminiCLI: ("Quota via /stats model", "https://geminicli.com/docs/resources/quota-and-pricing/#check-usage-and-limits")
        }
    }

    private func quotaMessage(_ message: String, symbol: String, palette: TokenlyPalette) -> some View {
        Label(message, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(palette.mutedText)
    }

    private func quotaWindow(_ window: QuotaWindow, snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let status = snapshot.status(for: window, at: now)
        let remaining = snapshot.remaining(for: window, at: now)

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(window.title)
                Spacer()
                if let remaining {
                    Text("\((Double(remaining) / 100).formatted(.percent)) remaining")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }
            if let remaining {
                GeometryReader { geometry in
                    Capsule()
                        .fill(palette.mutedText.opacity(0.18))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(statusColor(status, palette: palette))
                                .frame(width: geometry.size.width * CGFloat(remaining) / 100)
                        }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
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
            .labelStyle(StatusLabelStyle(tint: statusColor(status, palette: palette)))
            .font(.caption)
            .foregroundStyle(palette.mutedText)
    }

    private func statusColor(_ status: QuotaStatus, palette: TokenlyPalette) -> Color {
        switch status {
        case .healthy: palette.accent
        case .nearLimit: .orange
        case .exhausted: .red
        case .unavailable, .awaitingRefresh, .stale: palette.mutedText
        }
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
