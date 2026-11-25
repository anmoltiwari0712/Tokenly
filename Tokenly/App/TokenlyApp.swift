import SwiftUI

@main
struct TokenlyApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor(TokenlyAppDelegate.self) private var appDelegate
    @State private var selection: SidebarPage? = .overview
    @State private var quotaFeed: DemoQuotaFeed
    @AppStorage("quotaIndicator") private var indicator: QuotaIndicator = .icon
    @AppStorage("quotaIndicatorProvider") private var indicatorProvider: ProviderID = .codex

    init() {
        let feed = DemoQuotaFeed()
        _quotaFeed = State(initialValue: feed)
        publishWidgetSnapshot(feed.snapshot)
    }

    var body: some Scene {
        Window("Tokenly", id: Self.mainWindowID) {
            MainWindowView(selection: $selection)
                .frame(minWidth: 640, minHeight: 480)
                .onOpenURL { url in
                    switch TokenlyWidgetLink(url: url) {
                    case .overview: selection = .overview
                    case .providers: selection = .providers
                    case nil: break
                    }
                }
        }
        .defaultSize(width: 1000, height: 700)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            QuotaMenu(
                snapshot: quotaFeed.snapshot,
                indicator: $indicator,
                indicatorProvider: $indicatorProvider,
                refresh: {
                    quotaFeed.refresh()
                    publishWidgetSnapshot(quotaFeed.snapshot)
                },
                selectPage: { selection = $0 }
            )
        } label: {
            let title = indicator.label(for: quotaFeed.snapshot, selectedProvider: indicatorProvider)
            Label {
                if let title {
                    Text(title).monospacedDigit()
                }
            } icon: {
                Image(systemName: "gauge.with.dots.needle.50percent")
            }
            .labelStyle(.titleAndIcon)
            .accessibilityLabel(title.map { "Tokenly demo quotas, \($0)" } ?? "Tokenly demo quotas")
        }
        .menuBarExtraStyle(.window)
    }

    private func publishWidgetSnapshot(_ snapshot: QuotaSnapshot) {
        Task { await WidgetSnapshotPublisher.shared.publish(snapshot) }
    }
}

private final class TokenlyAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
