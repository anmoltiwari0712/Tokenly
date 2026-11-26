import SwiftUI

struct MainWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: SidebarPage?
    let quotaMonitor: QuotaMonitor
    let usage: UsageOverviewModel
    let projects: ProjectAnalyticsModel
    let billing: LiveBillingMonitor
    let access: ProviderAccess
    @State private var overviewRange: OverviewRange = .week

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let page = selection ?? .overview

        NavigationSplitView {
            List(SidebarPage.allCases, selection: $selection) { page in
                Label(page.title, systemImage: page.symbol)
                    .tag(page)
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top, spacing: 0) {
                Text("tokenly.")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                if page == .overview {
                    OverviewDashboard(range: $overviewRange, usage: usage)
                } else if page == .providers {
                    ScrollView {
                        QuotaPanel(monitor: quotaMonitor, dashboard: true) { provider in
                            usage.selectProvider(provider)
                            overviewRange = .allTime
                            selection = .overview
                        } history: { provider in
                            usageDescription(for: provider)
                        }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                    }
                    .background(palette.background)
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
                    WidgetSetupDashboard()
                } else {
                    pagePlaceholder(for: page, palette: palette)
                }
            }
            .navigationTitle(page.title)
        }
        .tint(palette.accent)
        .onChange(of: selection) { previous, next in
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

    private func pagePlaceholder(for page: SidebarPage, palette: TokenlyPalette) -> some View {
        VStack(spacing: 12) {
            Image(systemName: page.symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(palette.accent)
                .frame(width: 54, height: 54)
                .background(palette.secondarySurface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)

            Text(page.placeholder)
                .foregroundStyle(palette.mutedText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background)
    }
}
