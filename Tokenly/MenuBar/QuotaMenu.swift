import SwiftUI

struct QuotaMenu: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    let snapshot: QuotaSnapshot
    @Binding var indicator: QuotaIndicator
    @Binding var indicatorProvider: ProviderID
    let refresh: () -> Void
    let selectPage: (SidebarPage) -> Void

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let refreshDates = [snapshot.updatedAt] + snapshot.upcomingResets(after: snapshot.updatedAt).map(\.reset)

        TimelineView(.explicit(refreshDates)) { timeline in
            VStack(alignment: .leading, spacing: 12) {
                header(palette: palette)
                Divider()

                VStack(spacing: 10) {
                    ForEach(snapshot.providers) { quota in
                        quotaRow(quota, now: timeline.date, palette: palette)
                    }
                }

                Divider()
                upcomingResets(now: timeline.date, palette: palette)
                Divider()
                actions
            }
            .padding(14)
        }
        .controlSize(.small)
        .frame(width: 350)
    }

    private func header(palette: TokenlyPalette) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Provider quotas")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Demo quotas")
                    .font(.caption)
                    .foregroundStyle(palette.mutedText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Text("Updated \(snapshot.updatedAt.formatted(date: .omitted, time: .standard))")
                    .font(.caption2)
                    .foregroundStyle(palette.mutedText)
                    .monospacedDigit()
            }
        }
    }

    private func quotaRow(_ quota: ProviderQuota, now: Date, palette: TokenlyPalette) -> some View {
        let tint = statusColor(quota.status, palette: palette)

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(quota.id.quotaName, systemImage: quota.id.quotaSymbol)
                    .font(.callout.weight(.semibold))
                Spacer()
                Text(quota.percentLabel)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .accessibilityHidden(quota.remainingPercent == nil)
            }

            if let percent = quota.remainingPercent {
                ProgressView(value: Double(percent), total: 100)
                    .tint(tint)
                    .accessibilityHidden(true)
            }

            HStack {
                Label(quota.status.rawValue, systemImage: quota.status.symbol)
                    .labelStyle(StatusLabelStyle(tint: tint))
                Spacer()
                if let reset = quota.resetsAt, reset <= now {
                    Text("Reset due")
                } else if let window = quota.window {
                    Text(window)
                }
            }
            .font(.caption)
            .foregroundStyle(palette.mutedText)
        }
        .accessibilityElement(children: .combine)
    }

    private func upcomingResets(now: Date, palette: TokenlyPalette) -> some View {
        let upcoming = snapshot.upcomingResets(after: now)

        return VStack(alignment: .leading, spacing: 6) {
            Text("Upcoming resets")
                .font(.callout.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            if upcoming.isEmpty {
                Text("No upcoming resets")
                    .foregroundStyle(palette.mutedText)
            }

            ForEach(upcoming, id: \.quota.id) { quota, reset in
                HStack {
                    Text(quota.id.quotaName)
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Text(timerInterval: snapshot.updatedAt...reset, countsDown: true)
                        .monospacedDigit()
                        .accessibilityLabel("Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.caption)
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
                        ForEach(snapshot.providers) { quota in
                            Text(quota.id.quotaName).tag(quota.id)
                        }
                    }
                }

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

    private func statusColor(_ status: QuotaStatus, palette: TokenlyPalette) -> Color {
        switch status {
        case .healthy: palette.accent
        case .nearLimit: .orange
        case .exhausted: .red
        case .unavailable: palette.mutedText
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
