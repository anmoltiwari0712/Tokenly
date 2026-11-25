import SwiftUI

struct MainWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: SidebarPage?
    let quotaMonitor: QuotaMonitor
    @State private var overviewRange: OverviewRange = .week
    @State private var usage = UsageOverviewModel()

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
                        QuotaPanel(monitor: quotaMonitor)
                            .frame(maxWidth: 480)
                            .padding(24)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(palette.background)
                } else {
                    pagePlaceholder(for: page, palette: palette)
                }
            }
            .navigationTitle(page.title)
        }
        .tint(palette.accent)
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
