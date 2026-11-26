import SwiftUI

struct RootSplitView: View {
    @Bindable var store: TokenlyStore
    @State private var showHudPopover = false

    var body: some View {
        NavigationSplitView {
            TokenlySidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 224, ideal: 236, max: 260)
        } detail: {
            VStack(spacing: 0) {
                RootTopBarView(store: store, showHudPopover: $showHudPopover)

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
        .navigationSplitViewStyle(.balanced)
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
                    Text("Weekly Quotas")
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
                                Text("\(primary.remainingPct.formatted(.number.precision(.fractionLength(0...1))))% left")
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
        .background(TokenlyPalette.sidebar)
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
            }
        }
    }
}

// MARK: - Top Toolbar

private struct RootTopBarView: View {
    @Bindable var store: TokenlyStore
    @Binding var showHudPopover: Bool

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(store.activePage.sectionGroup)
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textMuted)
                Text("/")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.controlBorder)
                Text(store.activePage.breadcrumbTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
            }

            Spacer()

            // Menu Bar HUD Popover Trigger
            Button {
                showHudPopover.toggle()
            } label: {
                Label("Menu Bar HUD", systemImage: "menubar.rectangle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(showHudPopover ? TokenlyPalette.greenText : TokenlyPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(showHudPopover ? TokenlyPalette.green.opacity(0.12) : TokenlyPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(showHudPopover ? TokenlyPalette.green.opacity(0.45) : TokenlyPalette.controlBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showHudPopover, arrowEdge: .bottom) {
                MenuBarExtraHUDView(store: store, onDismiss: { showHudPopover = false })
            }

            // Theme Switch
            Button {
                store.isDarkMode.toggle()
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
            .help(store.isDarkMode ? "Switch to light mode" : "Switch to dark mode")

            // Export CSV
            Button {
                store.exportCurrentViewCsv()
            } label: {
                Label("Export CSV", systemImage: "square.and.arrow.down")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(store.isDarkMode ? Color(hex: 0x111418) : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(TokenlyPalette.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .frame(height: 48)
        .background(TokenlyPalette.surface)
        .overlay(alignment: .bottom) {
            Divider().overlay(TokenlyPalette.border)
        }
    }
}

// MARK: - Native MenuBarExtra HUD View

struct MenuBarExtraHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore
    var onDismiss: (() -> Void)? = nil

    private var primaryProviders: [ProviderStatus] {
        store.providers.filter { $0.id == .codex || $0.id == .antigravity }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("MenuBarExtra Preview")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textMuted)
                Spacer()
                Text("542.77M · $84.90")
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
                        Text("7-Day Recorded")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textMuted)
                        Text("542.77M")
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("5h Reset In")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textMuted)
                        Text(TokenlyFormat.countdown(store.fiveHourRemainingSeconds))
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
                                            Text("\(TokenlyFormat.volume(provider.lifetimeTokensM)) lifetime")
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
                        Text("97.7%")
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
