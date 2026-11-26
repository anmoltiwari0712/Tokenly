import SwiftUI

struct MainWindowView: View {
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
            .onAppear {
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
