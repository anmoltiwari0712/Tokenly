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

struct QuotaPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let monitor: QuotaMonitor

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
                if monitor.isRefreshing {
                    Text("Checking Codex…")
                } else if monitor.refreshFailed {
                    Text("Codex refresh unavailable")
                } else if let updated = snapshot.updatedAt {
                    let stale = snapshot.staleAt.map { $0 <= now } ?? false
                    Text("\(stale ? "Stale · " : "")Updated \(updated.formatted(date: .abbreviated, time: .shortened))")
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(palette.mutedText)
            Spacer()
            Button(action: monitor.refresh) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(monitor.isRefreshing)
        }
    }

    private func quotaRow(_ provider: ProviderID, snapshot: QuotaSnapshot, now: Date, palette: TokenlyPalette) -> some View {
        let windows = snapshot.quota(for: provider)?.windows ?? []

        return VStack(alignment: .leading, spacing: 6) {
            Label(provider.quotaName, systemImage: provider.quotaSymbol)
                .font(.callout.weight(.semibold))
            if windows.isEmpty {
                statusLabel(.unavailable, palette: palette)
            }
            ForEach(windows) { window in
                quotaWindow(window, snapshot: snapshot, now: now, palette: palette)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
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
                ProgressView(value: Double(remaining), total: 100)
                    .tint(statusColor(status, palette: palette))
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
