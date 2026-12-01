import AppKit
import SwiftUI

struct RootSplitView: View {
    @Bindable var store: TokenlyStore
    @State private var showHudPopover = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isFullScreen = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            TokenlySidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 224, ideal: 236, max: 260)
        } detail: {
            VStack(spacing: 0) {
                RootTopBarView(
                    store: store,
                    showHudPopover: $showHudPopover,
                    columnVisibility: $columnVisibility,
                    showsSidebarButton: isFullScreen
                )

                ScrollView {
                    Group {
                        switch store.activePage {
                        case .overview:
                            OverviewView(store: store)
                        case .providers:
                            ProvidersView(store: store)
                        case .projects:
                            ProjectsView(store: store)
                        case .activity:
                            ActivityView(store: store)
                        case .models:
                            ModelsView(store: store)
                        case .finances:
                            FinancesView(store: store)
                        case .insights:
                            InsightsView(store: store)
                        case .reports:
                            ReportsView(store: store)
                        case .widgets:
                            WidgetsView(store: store)
                        case .settings:
                            SettingsView(store: store)
                        }
                    }
                    .frame(maxWidth: 1320, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                }
                .background(TokenlyPalette.canvas)
            }
        }
        .onPreferenceChange(ExportRowsPreference.self) { store.visibleExportRows = $0 }
        .navigationSplitViewStyle(.balanced)
        // The native toolbar draws a separate background over the detail column in full screen.
        .toolbar(isFullScreen ? .hidden : .automatic, for: .windowToolbar)
        .background {
            WindowFullScreenObserver(isFullScreen: $isFullScreen)
        }
    }
}

private struct WindowFullScreenObserver: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> ObserverView { ObserverView() }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.isFullScreen = $isFullScreen
    }

    final class ObserverView: NSView {
        var isFullScreen: Binding<Bool>?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
            guard let newWindow else { return }

            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(updateFullScreenState(_:)), name: name, object: newWindow
                )
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Window restoration may have entered full screen before this view was attached.
            Task { @MainActor [weak self] in
                self?.updateFullScreenState()
            }
        }

        @objc private func updateFullScreenState(_ notification: Notification? = nil) {
            guard let window, let isFullScreen else { return }
            let fullScreen = window.styleMask.contains(.fullScreen)
            if isFullScreen.wrappedValue != fullScreen {
                isFullScreen.wrappedValue = fullScreen
            }
        }
    }
}

// MARK: - Sidebar

private struct TokenlySidebarView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    private var codex: ProviderStatus? {
        store.providers.first { $0.id == .codex }
    }

    private var antigravity: ProviderStatus? {
        store.providers.first { $0.id == .antigravity }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Brand Header
            HStack {
                Button {
                    store.activePage = .overview
                } label: {
                    TokenlyLogoMark()
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .overlay(alignment: .bottom) {
                Divider().overlay(TokenlyPalette.border)
            }

            // Navigation Groups
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    navSection(title: "Workspace", pages: TokenlyPage.workspaceItems)
                    navSection(title: "Analysis", pages: TokenlyPage.analysisItems)
                    navSection(title: "Preferences", pages: TokenlyPage.preferenceItems)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 14)
            }

            Divider().overlay(TokenlyPalette.border)

            // Bottom Compact Live Quota Summary
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Provider quotas")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textMuted)
                    Spacer()
                    Button("Details") {
                        store.activePage = .providers
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(TokenlyPalette.green)
                }

                ForEach([codex, antigravity].compactMap { $0 }) { provider in
                    if let primary = provider.primaryWindow {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(provider.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                                Spacer()
                                let remaining = primary.remainingPct.formatted(.number.precision(.fractionLength(0...1))) + "% left"
                                Text(remaining).tokenlyMetricTransition(remaining)
                                    .font(.system(size: 11, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(TokenlyPalette.textSecondary)
                            }
                            HairlineProgressBar(
                                progress: primary.remainingPct,
                                color: provider.id.tint(for: colorScheme),
                                height: 4
                            )
                        }
                    }
                }
            }
            .padding(16)
        }
        .background { TokenlyPalette.sidebar.ignoresSafeArea(edges: .top) }
    }

    private func navSection(title: String, pages: [TokenlyPage]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(TokenlyPalette.textMuted)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            ForEach(pages) { page in
                let isActive = store.activePage == page
                Button {
                    store.activePage = page
                } label: {
                    HStack(spacing: 10) {
                        if page == .providers {
                            NetworkIcon(tint: isActive ? TokenlyPalette.green : TokenlyPalette.textMuted)
                                .frame(width: 16)
                        } else {
                            Image(systemName: page.systemImage)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 16)
                                .foregroundStyle(isActive ? TokenlyPalette.green : TokenlyPalette.textMuted)
                        }

                        Text(page.label)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isActive ? TokenlyPalette.greenText : TokenlyPalette.textPrimary)

                        Spacer()

                        if page == .providers, let remaining = antigravity?.primaryWindow?.remainingPct {
                            Text("\(Int(remaining.rounded()))%")
                                .font(.system(size: 11, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        isActive
                            ? TokenlyPalette.green.opacity(0.13)
                            : Color.clear
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
    }
}

// MARK: - Top Toolbar

private struct RootTopBarView: View {
    @Bindable var store: TokenlyStore
    @Binding var showHudPopover: Bool
    @Binding var columnVisibility: NavigationSplitViewVisibility
    let showsSidebarButton: Bool

    private var isSidebarHidden: Bool { columnVisibility == .detailOnly }
    private var sidebarAction: String { isSidebarHidden ? "Show Sidebar" : "Hide Sidebar" }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            toolbar(compact: false)
            toolbar(compact: true)
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background { TokenlyPalette.surface.ignoresSafeArea(edges: .top) }
        .overlay(alignment: .bottom) { Divider().overlay(TokenlyPalette.border) }
    }

    private func toolbar(compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            if showsSidebarButton {
                Button {
                    withAnimation {
                        columnVisibility = isSidebarHidden ? .all : .detailOnly
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(sidebarAction)
                .accessibilityLabel(sidebarAction)
                .keyboardShortcut("s", modifiers: [.control, .command])
            }

            HStack(spacing: 8) {
                if !compact {
                    Text(store.activePage.sectionGroup)
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.textMuted)
                    Text("/")
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.controlBorder)
                }
                Text(store.activePage == .projects && store.projectModel?.selection != nil
                     ? "Project details" : store.activePage.breadcrumbTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                    .lineLimit(1)
            }.fixedSize(horizontal: !compact, vertical: false)

            Spacer(minLength: 0)

            // Keep-Awake Live Utility Pill
            if let wake = store.wakeController {
                let awakeOn = wake.mode != .off
                Button {
                    if wake.mode == .off {
                        wake.enableSmartAuto()
                    } else {
                        wake.turnOff()
                    }
                } label: {
                    Label(
                        wake.isAssertionHeld ? "Awake" : (awakeOn ? "Auto" : "Keep-Awake"),
                        systemImage: wake.isAssertionHeld ? "bolt.fill" : "cup.and.saucer"
                    )
                    .labelStyle(compact ? AnyToolbarLabelStyle.icon : AnyToolbarLabelStyle.full)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(wake.isAssertionHeld ? TokenlyPalette.greenText : (awakeOn ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(wake.isAssertionHeld ? TokenlyPalette.green.opacity(0.12) : TokenlyPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(wake.isAssertionHeld ? TokenlyPalette.green.opacity(0.45) : TokenlyPalette.controlBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Agent Keep-Awake")
                .help(wake.evaluation.reason)
            }

            // Builder's Focus Alert Pill (only when expiring capacity nudges exist)
            if let monitor = store.quotaMonitor, !monitor.activeFocusNudges.isEmpty {
                Button {
                    store.activePage = .providers
                } label: {
                    Label("\(monitor.activeFocusNudges.count) Focus", systemImage: "flame.fill")
                        .labelStyle(compact ? AnyToolbarLabelStyle.icon : AnyToolbarLabelStyle.full)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TokenlyPalette.amber)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(TokenlyPalette.amber.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(TokenlyPalette.amber.opacity(0.45), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Builder's Focus Radar")
                .help(monitor.topFocusNudge?.headline ?? "Expiring quota alerts")
            }

            // Theme Switch
            Button {
                store.toggleTheme()
            } label: {
                Image(systemName: store.isDarkMode ? "sun.max" : "moon")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                    .frame(width: 30, height: 28)
                    .background(TokenlyPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.isDarkMode ? "Switch to light mode" : "Switch to dark mode")
            .help(store.isDarkMode ? "Switch to light mode" : "Switch to dark mode")

            // Export CSV
            Button {
                store.exportCurrentViewCsv()
            } label: {
                Label("Export CSV", systemImage: "square.and.arrow.down")
                    .labelStyle(compact ? AnyToolbarLabelStyle.icon : AnyToolbarLabelStyle.full)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(store.isDarkMode ? Color(hex: 0x111418) : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(TokenlyPalette.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(!store.canExport)
            .accessibilityLabel("Export CSV")
        }
    }

    private enum AnyToolbarLabelStyle: LabelStyle {
        case icon, full

        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 6) {
                configuration.icon
                if self == .full { configuration.title }
            }
        }
    }
}

// MARK: - Native MenuBarExtra HUD View

struct MenuBarExtraHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore
    var onDismiss: (() -> Void)? = nil

    private var primaryProviders: [ProviderStatus] {
        store.providers.filter { $0.primaryWindow != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("MenuBarExtra Preview")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textMuted)
                Spacer()
                Text(TokenlyFormat.usd(store.totals.usdEstimate, isPartial: store.totals.partiallyPriced))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(TokenlyPalette.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(TokenlyPalette.surfaceMuted)

            Divider().overlay(TokenlyPalette.divider)

            VStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(store.range.label) recorded")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textMuted)
                        Text(TokenlyFormat.count(store.totals.knownTokens))
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Next reset")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textMuted)
                        Text(store.nextReset)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.indigo)
                    }
                }

                Divider().overlay(TokenlyPalette.divider)

                VStack(spacing: 10) {
                    ForEach(primaryProviders) { provider in
                        if let primary = provider.primaryWindow {
                            Button {
                                store.activePage = .providers
                                onDismiss?()
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(provider.name)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(TokenlyPalette.textPrimary)
                                            Spacer()
                                            Text(provider.lifetimeLabel)
                                                .font(.system(size: 11, design: .monospaced))
                                                .monospacedDigit()
                                                .foregroundStyle(TokenlyPalette.textMuted)
                                        }
                                        HairlineProgressBar(
                                            progress: primary.remainingPct,
                                            color: provider.id.tint(for: colorScheme),
                                            height: 4
                                        )
                                    }

                                    Text("\(primary.remainingPct.formatted(.number.precision(.fractionLength(0...1))))%")
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .monospacedDigit()
                                        .frame(width: 44, alignment: .trailing)
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(TokenlyPalette.divider)

                HStack {
                    HStack(spacing: 4) {
                        Text("Cache share:")
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Text(TokenlyFormat.percent(store.totals.cachePercent))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                    }
                    .font(.system(size: 12))

                    Spacer()

                    Button("Configure Widgets") {
                        store.activePage = .widgets
                        onDismiss?()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.green)
                }
            }
            .padding(16)
        }
        .frame(width: 332)
        .background(TokenlyPalette.surface)
    }
}
