import SwiftUI
import UserNotifications

@main
enum TokenlyEntryPoint {
    static func main() {
        if CommandLine.arguments.dropFirst() == ["--capture-claude-quota"] {
            if let quota = try? ClaudeQuotaCapture.capture(from: .standardInput), !quota.windows.isEmpty {
                let labels = quota.windows.map { "\($0.title) \($0.percentLabel) left" }
                print(labels.joined(separator: " · "))
            }
            return
        }
        TokenlyApp.main()
    }
}

struct TokenlyApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor(TokenlyAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var selection: SidebarPage? = .overview
    @AppStorage("workspaceAppearance") private var appearance: WorkspaceAppearance = .dark
    @AppStorage("hasSeenProviderSetup") private var hasSeenProviderSetup = false
    @AppStorage("quotaIndicator") private var indicator: QuotaIndicator = .icon
    @AppStorage("quotaIndicatorProvider") private var indicatorProvider: ProviderID = .codex
    @AppStorage("hudShowMenuBar") private var showMenuBarHUD = true

    var body: some Scene {
        Window("Tokenly", id: Self.mainWindowID) {
            MainWindowView(selection: $selection, quotaMonitor: appDelegate.quotaMonitor,
                               usage: appDelegate.usageOverview, projects: appDelegate.projects,
                               access: appDelegate.providerAccess, wakeController: appDelegate.wakeController,
                               edgeHUDController: appDelegate.edgeHUDController,
                               notchHUDController: appDelegate.notchHUDController,
                               licenseController: appDelegate.licenseController,
                               desktopWidgetManager: appDelegate.desktopWidgetManager)
                .preferredColorScheme(appearance.scheme)
                .frame(minWidth: 640, minHeight: 480)
                .onAppear {
                    if !hasSeenProviderSetup {
                        hasSeenProviderSetup = true
                        if selection == .overview { selection = .settings }
                    }
                    let openPageHandler: (SidebarPage) -> Void = { page in
                        selection = page
                        openWindow(id: Self.mainWindowID)
                        NSApp.activate()
                    }
                    appDelegate.edgeHUDController.configure(
                        quotaMonitor: appDelegate.quotaMonitor,
                        wakeController: appDelegate.wakeController,
                        onOpenPage: openPageHandler
                    )
                    appDelegate.notchHUDController.configure(
                        quotaMonitor: appDelegate.quotaMonitor,
                        wakeController: appDelegate.wakeController,
                        onOpenPage: openPageHandler
                    )
                }
                .onOpenURL { url in
                    switch TokenlyWidgetLink(url: url) {
                    case .overview: selection = .overview
                    case .providers: selection = .providers
                    case .project(let id):
                        appDelegate.projects.open(id.map(ProjectSelection.project), range: .week)
                        selection = .projects
                    case nil: break
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 790)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    selection = .settings
                    openWindow(id: Self.mainWindowID)
                    NSApp.activate()
                }.keyboardShortcut(",", modifiers: .command)
            }
        }

        MenuBarExtra(isInserted: $showMenuBarHUD) {
            QuotaMenu(
                monitor: appDelegate.quotaMonitor,
                wakeController: appDelegate.wakeController,
                indicator: $indicator,
                indicatorProvider: $indicatorProvider,
                selectPage: { selection = $0 }
            )
        } label: {
            let monitor = appDelegate.quotaMonitor
            let title = indicator.label(for: monitor.snapshot, selectedProvider: indicatorProvider, at: monitor.indicatorDate)
            if let title {
                Label(title, systemImage: "chart.bar.fill")
                    .labelStyle(.titleAndIcon)
                    .monospacedDigit()
                    .accessibilityLabel("Tokenly quotas, \(title)")
            } else {
                Image(systemName: "chart.bar.fill")
                    .accessibilityLabel("Tokenly quotas")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
private final class TokenlyAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let quotaMonitor = QuotaMonitor()
    let usageOverview = UsageOverviewModel()
    let projects = ProjectAnalyticsModel()
    let providerAccess = ProviderAccess()
    let wakeController = AgentWakeController()
    let edgeHUDController = ScreenEdgeHUDController()
    let notchHUDController = NotchHUDController()
    let licenseController = LicenseController()
    let desktopWidgetManager = DesktopWidgetManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isLight = UserDefaults.standard.string(forKey: "workspaceAppearance") == "Light"
        NSApp.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        UNUserNotificationCenter.current().delegate = self
        usageOverview.onActiveTranscriptActivity = { [weak wakeController] providers in
            wakeController?.recordTranscriptActivity(for: providers)
        }
        Task {
            await PricingCatalog.loadSavedConfiguration()
            quotaMonitor.refresh()
            projects.refresh()
            usageOverview.startMonitoring(projects: projects, access: providerAccess)
            wakeController.startMonitoring()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        wakeController.releaseAssertion()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
