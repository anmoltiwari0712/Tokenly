import AppKit
import ServiceManagement
import SwiftUI

enum WorkspaceAppearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsDashboard: View {
    @AppStorage("workspaceAppearance") private var appearance: WorkspaceAppearance = .system
    @AppStorage("dashboardNumberFormat") private var numberFormat: DashboardNumberFormat = .international
    let access: ProviderAccess
    let usage: UsageOverviewModel
    let projects: ProjectAnalyticsModel
    let quotas: QuotaMonitor
    let navigate: (SidebarPage) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    private enum Category: String, CaseIterable {
        case general = "General", imports = "Imports", privacy = "Privacy"
    }
    @State private var category: Category = .imports
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var confirmingClear = false
    @State private var issue: String?
    @State private var showDiagnostics = false
    @State private var didClear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DashboardHeading("Workspace settings", "Manage imports, permissions, and local data.")
                Picker("Settings category", selection: $category) {
                    ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                if category == .general {
                    section("Appearance") {
                        Picker("Window appearance", selection: $appearance) {
                            ForEach(WorkspaceAppearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented).fixedSize()
                        Picker("Usage number format", selection: $numberFormat) {
                            ForEach(DashboardNumberFormat.allCases, id: \.self) { format in
                                Text(format.rawValue + " · " + format.compact(1_234_567)).tag(format)
                            }
                        }.fixedSize()
                    }
                }
                if category == .imports {
                    section("Provider setup") {
                        Text("Run a session in your coding tool to record usage. Tokenly checks enabled folders automatically.")
                            .foregroundStyle(.secondary)
                        ForEach(ProviderID.allCases, id: \.self) { provider in
                            Divider()
                            providerRow(provider)
                        }
                        Divider()
                        ViewThatFits(in: .horizontal) {
                            HStack { providersButton; widgetsButton }
                            VStack(alignment: .leading) { providersButton; widgetsButton }
                        }
                    }.disabled(usage.isClearingHistory)

                }
                if category == .general {
                    section("Notifications and login") {
                        Toggle("Quota alerts", isOn: Binding(get: { quotas.notificationsEnabled },
                            set: { quotas.setNotificationsEnabled($0) }))
                            .disabled(quotas.isRequestingNotifications)
                        Stepper("Warn at \(quotas.warningPercent)% remaining", value: Binding(
                            get: { quotas.warningPercent }, set: { quotas.setWarningPercent($0) }), in: 1...99)
                            .fixedSize().monospacedDigit()
                        Text("Applies to quota colors and enabled notifications. A fully used allowance is always marked exhausted.")
                            .font(.caption).foregroundStyle(.secondary)
                        if quotas.notificationAuthorization == .denied {
                            Label("Notifications are disabled in System Settings.", systemImage: "bell.slash")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Divider()
                        Toggle("Launch at login", isOn: Binding(get: {
                            loginStatus == .enabled || loginStatus == .requiresApproval
                        }, set: { changeLogin($0) }))
                            .disabled(loginStatus == .notFound)
                        if loginStatus == .requiresApproval || loginStatus == .notFound {
                            Text(loginStatus == .requiresApproval
                                 ? "Approve Tokenly in System Settings under Login Items."
                                 : "Install Tokenly in Applications to use this setting.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    }

                }
                if category == .privacy {
                    section("Privacy and data") {
                        Text("Usage is processed on this Mac. Tokenly reads provider history and saves usage counts, times, costs, and project attribution.")
                            .foregroundStyle(.secondary)
                        Text("Clearing history removes imported usage, saved project attribution, and project widget data. Imports pause until you resume them.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Clear Local Usage History…", role: .destructive) { confirmingClear = true }
                            .disabled(usage.isClearingHistory)
                        if usage.isClearingHistory { ProgressView("Clearing history…").controlSize(.small) }
                        if didClear { Label("Local usage history cleared.", systemImage: "checkmark.circle").font(.caption) }
                    }

                }
                if category == .imports {
                    section("Diagnostics") {
                        DisclosureGroup("Local import details", isExpanded: $showDiagnostics) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(ProviderID.allCases, id: \.self) { provider in diagnostics(provider) }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(TokenlyPalette(colorScheme: colorScheme).background)
        .task { await quotas.refreshNotificationAuthorization() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                loginStatus = SMAppService.mainApp.status
                Task { await quotas.refreshNotificationAuthorization() }
            }
        }
        .confirmationDialog("Clear local usage history?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) {
                didClear = false
                Task {
                    do {
                        try await usage.clearHistory(projects: projects, access: access)
                        didClear = true
                    } catch {
                        issue = "Couldn’t clear usage history. Check available storage and try again."
                    }
                }
            }
        } message: {
            Text("This deletes Tokenly’s imported usage and project data and pauses all history imports. Your provider files and finance records remain available.")
        }
        .alert("Settings", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button("OK", role: .cancel) { issue = nil }
        } message: { Text(issue ?? "") }
    }

    private var providersButton: some View {
        Button("Open Providers", systemImage: "point.3.connected.trianglepath.dotted") { navigate(.providers) }
    }

    private var widgetsButton: some View {
        Button("Widget Setup", systemImage: "square.grid.2x2") { navigate(.widgets) }
    }

    private func providerRow(_ provider: ProviderID) -> some View {
        let state = access.state(for: provider)
        return HStack(alignment: .top, spacing: 10) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.quotaName).fontWeight(.medium)
                    Text(state.rawValue).font(.caption).foregroundStyle(.secondary)
                }
            } icon: { AgentGlyph(provider: provider) }
            Spacer(minLength: 4)
            Menu("History") {
                Button("Choose Folder…") { chooseFolder(provider) }
                Button("Use Default Folder") { changeAccess { access.useDefault(provider) } }
                if state == .paused {
                    Button("Resume Importing") { changeAccess { access.resume(provider) } }
                } else {
                    Button("Pause Importing") { changeAccess { access.pause(provider) } }
                }
                Button("Revoke Folder Access") { changeAccess { access.revoke(provider) } }
            }
            .fixedSize()
            .accessibilityLabel("\(provider.quotaName) history access")
        }
    }

    private func chooseFolder(_ provider: ProviderID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "Use Folder"
        panel.message = switch provider {
        case .codex: "Choose the Codex folder containing sessions or archived_sessions."
        case .claudeCode: "Choose the Claude Code folder containing projects."
        case .antigravity: "Choose the .gemini folder containing your Antigravity directories."
        case .geminiCLI: "Choose the .gemini storage folder containing tmp."
        }
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            try access.setFolder(folder, for: provider)
            usage.refreshMonitoring(projects: projects, access: access)
        } catch {
            issue = "Tokenly couldn’t save access to that folder. Select a readable local directory."
        }
    }

    private func changeAccess(_ change: () -> Void) {
        change()
        usage.refreshMonitoring(projects: projects, access: access)
    }

    private func changeLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            issue = "macOS couldn’t update Launch at login. Check Login Items in System Settings."
        }
        loginStatus = SMAppService.mainApp.status
    }

    private func diagnostics(_ provider: ProviderID) -> some View {
        let status = usage.importStatus(for: provider)
        return VStack(alignment: .leading, spacing: 3) {
            Text(provider.quotaName).font(.callout.weight(.medium))
            if access.state(for: provider) == .paused {
                Text("Importing paused.")
            } else if let issue = status?.message {
                Text(issue)
            } else if let report = status?.report {
                Text("\(report.filesFound.formatted()) files · \(report.inserted.formatted()) imported · \(report.duplicates.formatted()) duplicates")
                if report.unreadableLocations > 0 || report.unsupportedFiles > 0 || report.invalidRecords > 0 {
                    Text("\(report.unreadableLocations.formatted()) unreadable · \(report.unsupportedFiles.formatted()) unsupported · \(report.invalidRecords.formatted()) invalid records")
                }
                Text("\(report.filesChecked.formatted()) checked · \(report.unchangedFiles.formatted()) unchanged · \(report.incompleteFiles.formatted()) with incomplete tails")
                if let checked = status?.checkedAt {
                    Text("Last checked \(checked.formatted(date: .abbreviated, time: .shortened))")
                }
            } else {
                Text("Waiting for the first scan.")
            }
        }
        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashboardSurface()
    }
}

struct WidgetSetupDashboard: View {
    let quotas: QuotaMonitor
    @State private var multipleAgents = false
    @State private var previewAgent: ProviderID = .codex
    @Environment(\.colorScheme) private var colorScheme

    private var widgetIsEmbedded: Bool {
        let extensionURL = Bundle.main.builtInPlugInsURL?.appendingPathComponent("TokenlyWidgets.appex")
        return extensionURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DashboardHeading("Desktop widgets", "Keep quota windows and project activity in view.")
                HStack {
                    Picker("Widget preview", selection: $multipleAgents) {
                        Text("Single provider").tag(false)
                        Text("Provider grid").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    if !multipleAgents {
                        DashboardMenu(title: "Preview agent", value: previewAgent.quotaName, symbol: previewAgent.quotaSymbol) {
                            Picker("Preview agent", selection: $previewAgent) {
                                ForEach(ProviderID.allCases, id: \.self) { Text($0.quotaName).tag($0) }
                            }.pickerStyle(.inline)
                        }
                    }
                }
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if multipleAgents {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
                            ForEach(ProviderID.allCases, id: \.self) { preview($0, now: context.date) }
                        }
                    } else {
                        preview(previewAgent, now: context.date).frame(width: 185)
                    }
                }
                Divider().padding(.vertical, 4)
                Text("Add to desktop").font(.headline).accessibilityAddTraits(.isHeader)
                if !widgetIsEmbedded {
                    Label("Widget extension unavailable in this build. Use a signed Tokenly build with widgets.", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
                Label("Control-click the desktop and choose Edit Widgets.", systemImage: "cursorarrow.click")
                Label("Search for Tokenly and drag a widget onto your desktop.", systemImage: "magnifyingglass")
                Label("Control-click a widget and choose Edit Widget to select a provider or project.", systemImage: "slider.horizontal.3")
                Divider()
                Text("Provider Quota and Provider Quotas show provider-reported allowance. Project Tracker shows seven days of recorded project activity.")
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxWidth: 800, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(TokenlyPalette(colorScheme: colorScheme).background)
    }
    private func preview(_ agent: ProviderID, now: Date) -> some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        let quota = quotas.snapshot.quota(for: agent)
        let window = quota?.tightestWindow
        let status = quota?.status(for: window, at: now) ?? .unavailable
        return VStack(alignment: .leading, spacing: 8) {
            HStack { AgentGlyph(provider: agent); Text(agent.quotaName).font(.headline) }
            Spacer(minLength: 4)
            if let remaining = quota?.remaining(for: window, at: now), let window {
                Text(window.percentLabel + " left").font(.title2.weight(.semibold)).monospacedDigit()
                ShareMeter(fraction: remaining / 100, tint: palette.color(for: status))
                Text(window.title).font(.caption).foregroundStyle(.secondary)
            } else { Label(status.rawValue, systemImage: status.symbol).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, minHeight: 113, alignment: .leading)
            .padding(16).dashboardSurface().accessibilityElement(children: .combine)
    }
}
