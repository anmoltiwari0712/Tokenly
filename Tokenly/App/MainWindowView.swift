import SwiftUI

struct MainWindowView: View {
    @AppStorage("workspaceAppearance") private var appearance: WorkspaceAppearance = .dark
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: SidebarPage?
    let quotaMonitor: QuotaMonitor
    let usage: UsageOverviewModel
    let projects: ProjectAnalyticsModel
    let access: ProviderAccess
    let wakeController: AgentWakeController
    let edgeHUDController: ScreenEdgeHUDController
    let notchHUDController: NotchHUDController
    let licenseController: LicenseController
    let desktopWidgetManager: DesktopWidgetManager
    @State private var store = TokenlyStore()

    var body: some View {
        RootSplitView(store: store)
            .preferredColorScheme(store.isDarkMode ? .dark : .light)
            .task(id: store.query) { [query = store.query] in await store.load(query) }
            .onAppear {
                store.applySystemAppearance()
                store.edgeHUDController = edgeHUDController
                store.notchHUDController = notchHUDController
                store.licenseController = licenseController
                store.desktopWidgetManager = desktopWidgetManager
                desktopWidgetManager.configure(store: store)
                store.connect(
                    quotaMonitor: quotaMonitor,
                    usage: usage,
                    projects: projects,
                    access: access,
                    wakeController: wakeController
                )
                if let selection {
                    store.activePage = TokenlyPage(selection)
                }
            }
            .onChange(of: appearance) { _, newApp in
                let shouldBeDark = (newApp != .light)
                if store.isDarkMode != shouldBeDark {
                    store.isDarkMode = shouldBeDark
                    store.applySystemAppearance()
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
