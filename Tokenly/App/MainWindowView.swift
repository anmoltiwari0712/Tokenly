import SwiftUI

struct MainWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: SidebarPage?
    let quotaMonitor: QuotaMonitor
    let usage: UsageOverviewModel
    let projects: ProjectAnalyticsModel
    let billing: LiveBillingMonitor
    let access: ProviderAccess
    @State private var providerFilter: ProviderID?
    @State private var overviewRange: OverviewRange = .week
    @AppStorage("workspaceAppearance") private var appearance: WorkspaceAppearance = .system

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let page = selection ?? .overview

        NavigationSplitView {
            VStack(spacing: 0) {
                // Header: tokenly. brand mark + text
                HStack(spacing: 8) {
                    TokenlyBrandMark()
                    Text("tokenly.")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .frame(height: 48)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        sidebarGroup("Workspace", [.overview, .providers, .projects, .activity, .models], palette: palette)
                        sidebarGroup("Analysis", [.finances, .insights, .reports], palette: palette)
                        sidebarGroup("Preferences", [.widgets, .settings], palette: palette)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 14)
                }

                Spacer(minLength: 0)

                sidebarWeeklyQuotas(palette: palette)
            }
            .background(palette.secondarySurface)
            .navigationSplitViewColumnWidth(min: 210, ideal: 236, max: 260)
        } detail: {
            VStack(spacing: 0) {
                TokenlyTopBarView(
                    page: page,
                    appearance: $appearance,
                    colorScheme: colorScheme,
                    quotaMonitor: quotaMonitor,
                    usage: usage,
                    overviewRange: overviewRange,
                    onOpenQuotas: {
                        selection = .providers
                    }
                )
                Group {
                    if page == .overview || page == .activity || page == .models {
                        WorkspaceDashboard(page: page, range: $overviewRange, usage: usage, revision: projects.financeRevision,
                                           quotas: quotaMonitor) { agent in
                            providerFilter = agent
                            selection = .providers
                        } openProject: { id in
                            projects.open(id, range: overviewRange, provider: usage.source.providerID)
                            selection = .projects
                        } navigate: { selection = $0 }
                        .id(page)
                    } else if page == .providers {
                        ScrollView {
                            QuotaPanel(monitor: quotaMonitor, dashboard: true, selectedAgent: $providerFilter) { provider in
                                usage.selectProvider(provider)
                                overviewRange = .allTime
                                selection = .overview
                            } history: { provider in
                                usageDescription(for: provider)
                            }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(24)
                        }
                        .background(TokenlyPalette(colorScheme: colorScheme, referenceDashboard: true).background)
                    } else if page == .projects {
                        ProjectsDashboard(model: projects, usage: usage)
                    } else if page == .finances {
                        BillingDashboard(usage: usage, quotas: quotaMonitor, projects: projects, billing: billing)
                    } else if page == .reports || page == .insights {
                        UsageReportsDashboard(showsInsights: page == .insights, revision: projects.financeRevision,
                                              quotas: quotaMonitor).id(page)
                    } else if page == .settings {
                        SettingsDashboard(access: access, usage: usage, projects: projects, quotas: quotaMonitor) {
                            selection = $0
                        }
                    } else if page == .widgets {
                        WidgetSetupDashboard(quotas: quotaMonitor)
                    }
                }
            }
            .environment(\.referenceDashboard, [.overview, .providers, .projects, .activity, .models].contains(page))
            .navigationTitle(page.title)
        }
        .tint(palette.accent)
        .onChange(of: selection) { previous, next in
            if next == .models || next == .activity, usage.source == .demo { usage.source = .all }
            if previous == .projects && next != .projects { projects.open(nil) }
        }
    }

    private func usageDescription(for provider: ProviderID) -> ProviderRecordedUsage {
        if let period = usage.recordedUsage(for: provider), period.requests > 0 {
            return .recorded(period.tokens)
        }
        guard let status = usage.importStatus(for: provider) else { return .checking }
        if status.message != nil || (status.report?.unreadableLocations ?? 0) > 0 { return .unreadable }
        return .empty
    }

    private func sidebarGroup(_ title: String, _ pages: [SidebarPage], palette: TokenlyPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(palette.mutedText)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            ForEach(pages) { page in
                sidebarButton(page, palette: palette)
            }
        }
    }

    private func sidebarButton(_ p: SidebarPage, palette: TokenlyPalette) -> some View {
        let isSelected = (selection ?? .overview) == p
        let iconColor = isSelected ? palette.accent : (colorScheme == .dark ? Color(red: 0x7D/255.0, green: 0x85/255.0, blue: 0x94/255.0) : Color(red: 0x6E/255.0, green: 0x75/255.0, blue: 0x82/255.0))
        let textColor = isSelected ? palette.accent : (colorScheme == .dark ? Color(red: 0xC5/255.0, green: 0xCB/255.0, blue: 0xD6/255.0) : Color(red: 0x37/255.0, green: 0x3D/255.0, blue: 0x47/255.0))
        return Button {
            selection = p
        } label: {
            HStack(spacing: 10) {
                if p == .providers {
                    NetworkIcon(tint: iconColor)
                        .frame(width: 15, height: 15, alignment: .center)
                } else {
                    Image(systemName: p.symbol)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(iconColor)
                        .frame(width: 15, height: 15, alignment: .center)
                }

                Text(p.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(textColor)

                Spacer()

                if p == .providers, let pct = lowestRemainingQuota() {
                    Text(String(format: "%.0f%%", pct))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(isSelected ? palette.accent : palette.mutedText)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? palette.accent.opacity(0.14) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func lowestRemainingQuota() -> Double? {
        let snapshot = quotaMonitor.snapshot
        let pcts = ProviderID.allCases.compactMap { provider -> Double? in
            guard let quota = snapshot.quota(for: provider),
                  let window = quota.tightestWindow else { return nil }
            return quota.remaining(for: window, at: .now)
        }
        return pcts.min()
    }

    private func sidebarWeeklyQuotas(palette: TokenlyPalette) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let snapshot = quotaMonitor.snapshot
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Weekly Quotas")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Button {
                        selection = .providers
                    } label: {
                        Text("Details")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                }

                ForEach([ProviderID.codex, ProviderID.antigravity], id: \.self) { provider in
                    let quota = snapshot.quota(for: provider)
                    let window = quota?.tightestWindow
                    let remaining = window.flatMap { quota?.remaining(for: $0, at: now) }
                    let pctText: String = {
                        guard let remaining else { return "Unavailable" }
                        return remaining >= 99.5 ? String(format: "%.0f%% left", remaining) : String(format: "%.1f%% left", remaining)
                    }()
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(provider.quotaName)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(pctText)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.mutedText)
                        }
                        if let remaining {
                            ShareMeter(fraction: remaining / 100.0, tint: palette.tint(for: provider), height: 4)
                        } else {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(palette.elevatedSurface)
                                .frame(height: 4)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(palette.secondarySurface)
            .overlay(alignment: .top) {
                Divider()
            }
        }
    }
}

struct TokenlyBrandMark: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let accentGreen = isDark ? Color(red: 0x86/255.0, green: 0xEF/255.0, blue: 0xAC/255.0) : Color(red: 0x16/255.0, green: 0xA3/255.0, blue: 0x4A/255.0)
        let bg = isDark ? Color(red: 0x86/255.0, green: 0xEF/255.0, blue: 0xAC/255.0).opacity(0.16) : Color(red: 0x16/255.0, green: 0xA3/255.0, blue: 0x4A/255.0).opacity(0.14)

        HStack(alignment: .bottom, spacing: 2) {
            RoundedRectangle(cornerRadius: 1)
                .fill(accentGreen)
                .frame(width: 2.5, height: 5)
            RoundedRectangle(cornerRadius: 1)
                .fill(accentGreen)
                .frame(width: 2.5, height: 8)
            RoundedRectangle(cornerRadius: 1)
                .fill(accentGreen)
                .frame(width: 2.5, height: 11)
        }
        .padding(4)
        .frame(width: 20, height: 20)
        .background(bg)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct NetworkIcon: View {
    var tint: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let s = min(w, h)
            let u = s / 24.0

            let topRect = CGRect(x: 9 * u, y: 2 * u, width: 6 * u, height: 6 * u)
            let leftRect = CGRect(x: 2 * u, y: 16 * u, width: 6 * u, height: 6 * u)
            let rightRect = CGRect(x: 16 * u, y: 16 * u, width: 6 * u, height: 6 * u)

            var path = Path()
            path.move(to: CGPoint(x: 12 * u, y: 8 * u))
            path.addLine(to: CGPoint(x: 12 * u, y: 12 * u))
            path.move(to: CGPoint(x: 5 * u, y: 16 * u))
            path.addLine(to: CGPoint(x: 5 * u, y: 13 * u))
            path.addQuadCurve(to: CGPoint(x: 6 * u, y: 12 * u), control: CGPoint(x: 5 * u, y: 12 * u))
            path.addLine(to: CGPoint(x: 18 * u, y: 12 * u))
            path.addQuadCurve(to: CGPoint(x: 19 * u, y: 13 * u), control: CGPoint(x: 19 * u, y: 12 * u))
            path.addLine(to: CGPoint(x: 19 * u, y: 16 * u))

            let strokeStyle = StrokeStyle(lineWidth: 1.6 * u, lineCap: .round, lineJoin: .round)
            context.stroke(path, with: .color(tint), style: strokeStyle)
            context.stroke(Path(roundedRect: topRect, cornerRadius: 1.2 * u), with: .color(tint), style: strokeStyle)
            context.stroke(Path(roundedRect: leftRect, cornerRadius: 1.2 * u), with: .color(tint), style: strokeStyle)
            context.stroke(Path(roundedRect: rightRect, cornerRadius: 1.2 * u), with: .color(tint), style: strokeStyle)
        }
        .frame(width: 15, height: 15)
    }
}

/// Let the native outline view own focus, selection, and keyboard navigation.
/// The SwiftUI row draws the selected background for this sidebar alone.
private struct SidebarSelectionStyle: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var ancestor = superview
            while let view = ancestor {
                if let table = view as? NSTableView {
                    table.selectionHighlightStyle = .none
                    return
                }
                ancestor = view.superview
            }
        }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}
