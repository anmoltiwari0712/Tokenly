import AppKit
import SwiftUI

enum DesktopWidgetKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case quotaStrip = "Quota Pulse"
    case keepAwakePill = "Keep-Awake & Agents"
    case todaySavings = "Today’s Value & Cache"
    case focusCountdown = "Builder’s Focus"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .quotaStrip: "Live 4-agent remaining allowance bars"
        case .keepAwakePill: "1-click Keep-Awake & active agent processes"
        case .todaySavings: "Today’s tokens, API value, and cache savings"
        case .focusCountdown: "Top expiring 5-hour or weekly quota countdown"
        }
    }

    var size: CGSize {
        switch self {
        case .quotaStrip: CGSize(width: 288, height: 118)
        case .keepAwakePill: CGSize(width: 268, height: 96)
        case .todaySavings: CGSize(width: 268, height: 108)
        case .focusCountdown: CGSize(width: 280, height: 108)
        }
    }
}

@MainActor
@Observable
final class DesktopWidgetManager {
    private(set) var enabledWidgets: Set<DesktopWidgetKind>

    @ObservationIgnored private var panels: [DesktopWidgetKind: NSPanel] = [:]
    @ObservationIgnored private weak var store: TokenlyStore?

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: "enabledDesktopWidgets") ?? []
        self.enabledWidgets = Set(saved.compactMap(DesktopWidgetKind.init(rawValue:)))
    }

    func configure(store: TokenlyStore) {
        if self.store === store { return }
        self.store = store
        syncAll()
    }

    func isEnabled(_ kind: DesktopWidgetKind) -> Bool {
        enabledWidgets.contains(kind)
    }

    func toggle(_ kind: DesktopWidgetKind) {
        if enabledWidgets.contains(kind) {
            enabledWidgets.remove(kind)
        } else {
            enabledWidgets.insert(kind)
        }
        UserDefaults.standard.set(enabledWidgets.map(\.rawValue), forKey: "enabledDesktopWidgets")
        syncAll()
    }

    func syncAll() {
        guard let store else { return }
        for kind in DesktopWidgetKind.allCases {
            if enabledWidgets.contains(kind) {
                showPanel(for: kind, store: store)
            } else {
                panels[kind]?.orderOut(nil)
                panels.removeValue(forKey: kind)
            }
        }
    }

    private func showPanel(for kind: DesktopWidgetKind, store: TokenlyStore) {
        let size = kind.size
        if let existing = panels[kind] {
            existing.contentView = NSHostingView(
                rootView: DesktopWidgetCardView(kind: kind, store: store, onClose: { [weak self] in
                    self?.toggle(kind)
                })
            )
            existing.orderFrontRegardless()
            return
        }

        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let index = DesktopWidgetKind.allCases.firstIndex(of: kind) ?? 0
        let origin = NSPoint(
            x: screenFrame.maxX - size.width - 76,
            y: screenFrame.maxY - size.height - 48 - CGFloat(index) * 130
        )

        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentView = NSHostingView(
            rootView: DesktopWidgetCardView(kind: kind, store: store, onClose: { [weak self] in
                self?.toggle(kind)
            })
        )
        panel.orderFrontRegardless()
        panels[kind] = panel
    }
}

private struct DesktopWidgetCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: DesktopWidgetKind
    @Bindable var store: TokenlyStore
    let onClose: () -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(kind.rawValue)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(TokenlyPalette.textMuted)
                }
                .buttonStyle(.plain)
            }

            switch kind {
            case .quotaStrip:
                quotaStripContent
            case .keepAwakePill:
                keepAwakeContent
            case .todaySavings:
                todaySavingsContent
            case .focusCountdown:
                focusContent
            }
        }
        .padding(12)
        .frame(width: kind.size.width, height: kind.size.height, alignment: .topLeading)
        .background {
            ZStack {
                FrostedSurfaceEffect(material: .hudWindow)
                (isDark ? Color(hex: 0x0E0F11).opacity(0.88) : Color.white.opacity(0.84))
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var quotaStripContent: some View {
        let providers = store.providers
        HStack(spacing: 10) {
            ForEach(providers.prefix(4)) { provider in
                let remaining = provider.primaryWindow?.remainingPct
                let brandColor = provider.id.tint(for: colorScheme)
                let pid = ProviderID(rawValue: provider.id.rawValue)

                VStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .stroke(Color.primary.opacity(0.12), lineWidth: 3.5)
                        if let remaining {
                            Circle()
                                .trim(from: 0, to: min(1, max(0, remaining / 100)))
                                .stroke(brandColor, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        if let pid {
                            ProviderBrandLogo(
                                provider: pid,
                                color: remaining == nil ? brandColor.opacity(0.55) : brandColor,
                                size: 13
                            )
                        }
                    }
                    .frame(width: 34, height: 34)

                    Text(remaining.map { "\(Int($0.rounded()))%" } ?? "—")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Text(shortProviderLabel(provider.name))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func shortProviderLabel(_ name: String) -> String {
        switch name {
        case "Claude Code": "Claude"
        case "Gemini CLI": "Gemini"
        case "Antigravity": "Antigravity"
        default: name
        }
    }

    @ViewBuilder
    private var keepAwakeContent: some View {
        if let wake = store.wakeController {
            HStack(spacing: 10) {
                Button {
                    if wake.mode == .off { wake.enableSmartAuto() } else { wake.turnOff() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: wake.isAssertionHeld ? "bolt.fill" : "cup.and.saucer")
                            .foregroundStyle(wake.isAssertionHeld ? TokenlyPalette.green : TokenlyPalette.textSecondary)
                        Text(wake.isAssertionHeld ? "Awake" : (wake.mode == .off ? "Off" : "Auto"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .tokenlyControlSurface()
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(wake.activeProcesses.isEmpty
                         ? "No active agents"
                         : wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .lineLimit(1)
                    Text(wake.evaluation.reason)
                        .font(.system(size: 10.5))
                        .foregroundStyle(TokenlyPalette.textMuted)
                        .lineLimit(1)
                }
            }
        } else {
            Text("Keep-Awake unavailable")
                .font(.system(size: 11.5))
                .foregroundStyle(TokenlyPalette.textMuted)
        }
    }

    private var todaySavingsContent: some View {
        let totals = store.totals
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("API Value")
                    .font(.system(size: 10.5))
                    .foregroundStyle(TokenlyPalette.textMuted)
                Text(TokenlyFormat.usd(totals.usdEstimate, isPartial: totals.partiallyPriced))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(TokenlyPalette.textPrimary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Cache Savings")
                    .font(.system(size: 10.5))
                    .foregroundStyle(TokenlyPalette.textMuted)
                Text(TokenlyFormat.usd(totals.usdCacheSavings, isPartial: totals.partiallyPriced))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(TokenlyPalette.greenText)
            }
        }
    }

    @ViewBuilder
    private var focusContent: some View {
        if let nudge = store.quotaMonitor?.topFocusNudge {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(TokenlyPalette.amber)
                    Text(nudge.provider.quotaName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Spacer()
                    Text("\(Int(nudge.remainingPercent.rounded()))% left")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(TokenlyPalette.amber)
                }
                Text(nudge.headline)
                    .font(.system(size: 11.5))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                    .lineLimit(2)
            }
        } else {
            Text(store.quotaMonitor?.focusConfig.isEnabled == true
                 ? "All tracked windows have plenty of runway."
                 : "Enable Builder’s Focus Mode in Providers.")
                .font(.system(size: 11.5))
                .foregroundStyle(TokenlyPalette.textMuted)
        }
    }
}
