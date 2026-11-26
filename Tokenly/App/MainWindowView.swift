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
            List(selection: $selection) {
                navigationSection("Workspace", [.overview, .providers, .projects, .activity, .models])
                navigationSection("Analysis", [.finances, .insights, .reports])
                navigationSection("Preferences", [.widgets, .settings])
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 9) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 35, height: 35).accessibilityHidden(true)
                    Text("tokenly.").font(.system(size: 24, weight: .bold)).tracking(-1.4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .background(palette.secondarySurface)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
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

    private func navigationSection(_ title: String, _ pages: [SidebarPage]) -> some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        return Section(title) {
            ForEach(pages) { page in
                let selected = (selection ?? .overview) == page
                HStack(spacing: 9) {
                    Image(systemName: page.symbol).frame(width: 18).accessibilityHidden(true)
                        .foregroundStyle(selected ? palette.accent : palette.mutedText)
                    Text(page.title).fontWeight(selected ? .semibold : .regular)
                    Spacer()
                    if selected {
                        Capsule().fill(palette.accent).frame(width: 3, height: 12).accessibilityHidden(true)
                    }
                }
                .font(.system(size: 13)).foregroundStyle(palette.primaryText)
                .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 29)
                .background(selected ? palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .background { SidebarSelectionStyle().accessibilityHidden(true) }
                .tag(page)
            }
        }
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
