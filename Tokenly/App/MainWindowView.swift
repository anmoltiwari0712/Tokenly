import SwiftUI

struct MainWindowView: View {
    @AppStorage("workspaceAppearance") private var appearance: WorkspaceAppearance = .dark
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: SidebarPage?
    let quotaMonitor: QuotaMonitor
    let usage: UsageOverviewModel
    let projects: ProjectAnalyticsModel
    let billing: LiveBillingMonitor
    let access: ProviderAccess
    @State private var store = TokenlyStore()

    var body: some View {
        RootSplitView(store: store)
            .preferredColorScheme(store.isDarkMode ? .dark : .light)
            .onAppear {
                store.updateAppAppearance()
                store.connect(
                    quotaMonitor: quotaMonitor,
                    usage: usage,
                    projects: projects,
                    billing: billing,
                    access: access
                )
                if let selection {
                    store.activePage = TokenlyPage(selection)
                }
            }
            .onChange(of: store.isDarkMode) { _, _ in
                store.updateAppAppearance()
            }
            .onChange(of: appearance) { _, newApp in
                switch newApp {
                case .dark:
                    if !store.isDarkMode { store.isDarkMode = true }
                case .light:
                    if store.isDarkMode { store.isDarkMode = false }
                case .system:
                    let isSysDark = colorScheme == .dark
                    if store.isDarkMode != isSysDark { store.isDarkMode = isSysDark }
                }
            }
            .onChange(of: selection) { _, newPage in
                if let newPage, store.activePage.sidebarPage != newPage {
                    store.activePage = TokenlyPage(newPage)
                }
            }
            .onChange(of: store.activePage) { _, newPage in
                if selection != newPage.sidebarPage {
                    selection = newPage.sidebarPage
                }
            }
    }
}
