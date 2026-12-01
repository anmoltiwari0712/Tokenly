import AppKit
import SwiftUI

enum HUDPlacement: String, CaseIterable, Identifiable, Codable, Sendable {
    case menuBar = "Menu Bar only"
    case leftEdge = "Left Screen Edge"
    case rightEdge = "Right Screen Edge"
    case both = "Menu Bar + Screen Edge"

    var id: Self { self }

    var showsEdgeTab: Bool {
        self != .menuBar
    }

    var isLeftEdge: Bool {
        self == .leftEdge
    }
}

@MainActor
@Observable
final class ScreenEdgeHUDController {
    var placement: HUDPlacement {
        didSet {
            UserDefaults.standard.set(placement.rawValue, forKey: "hudPlacement")
            syncPanels()
        }
    }

    private(set) var isDrawerExpanded = false

    @ObservationIgnored private var tabPanel: NSPanel?
    @ObservationIgnored private var drawerPanel: NSPanel?
    @ObservationIgnored private weak var quotaMonitor: QuotaMonitor?
    @ObservationIgnored private weak var wakeController: AgentWakeController?
    @ObservationIgnored private var onOpenPage: ((SidebarPage) -> Void)?

    init() {
        let saved = UserDefaults.standard.string(forKey: "hudPlacement").flatMap(HUDPlacement.init(rawValue:)) ?? .rightEdge
        self.placement = saved
    }

    func configure(
        quotaMonitor: QuotaMonitor,
        wakeController: AgentWakeController,
        onOpenPage: @escaping (SidebarPage) -> Void
    ) {
        self.quotaMonitor = quotaMonitor
        self.wakeController = wakeController
        self.onOpenPage = onOpenPage
        syncPanels()
    }

    func toggleDrawer() {
        isDrawerExpanded.toggle()
        syncDrawer()
    }

    func closeDrawer() {
        guard isDrawerExpanded else { return }
        isDrawerExpanded = false
        syncDrawer()
    }

    func syncPanels() {
        guard placement.showsEdgeTab, quotaMonitor != nil else {
            tabPanel?.orderOut(nil)
            drawerPanel?.orderOut(nil)
            isDrawerExpanded = false
            return
        }

        ensureTabPanel()
        positionTabPanel()
        tabPanel?.orderFrontRegardless()
        syncDrawer()
    }

    private func ensureTabPanel() {
        if let tabPanel {
            tabPanel.contentView = NSHostingView(
                rootView: ScreenEdgeTabView(
                    controller: self,
                    quotaMonitor: quotaMonitor!,
                    wakeController: wakeController
                )
            )
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 54, height: 148),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentView = NSHostingView(
            rootView: ScreenEdgeTabView(
                controller: self,
                quotaMonitor: quotaMonitor!,
                wakeController: wakeController
            )
        )
        self.tabPanel = panel
    }

    private func positionTabPanel() {
        guard let tabPanel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        let width: CGFloat = 54
        let height: CGFloat = 148
        let x = placement.isLeftEdge ? frame.minX : (frame.maxX - width)
        let y = frame.midY - (height / 2)
        tabPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func syncDrawer() {
        guard isDrawerExpanded, placement.showsEdgeTab, let quotaMonitor else {
            drawerPanel?.orderOut(nil)
            return
        }

        let drawerWidth: CGFloat = 336
        let drawerHeight: CGFloat = 430

        if drawerPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: drawerWidth, height: drawerHeight),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            self.drawerPanel = panel
        }

        drawerPanel?.contentView = NSHostingView(
            rootView: ScreenEdgeDrawerView(
                controller: self,
                quotaMonitor: quotaMonitor,
                wakeController: wakeController,
                onOpenPage: { [weak self] page in
                    self?.closeDrawer()
                    self?.onOpenPage?(page)
                }
            )
        )

        if let screen = NSScreen.main ?? NSScreen.screens.first, let tabFrame = tabPanel?.frame {
            let x = placement.isLeftEdge
                ? tabFrame.maxX + 8
                : tabFrame.minX - drawerWidth - 8
            let clampedY = min(
                max(screen.visibleFrame.minY + 12, tabFrame.midY - drawerHeight / 2),
                screen.visibleFrame.maxY - drawerHeight - 12
            )
            drawerPanel?.setFrame(NSRect(x: x, y: clampedY, width: drawerWidth, height: drawerHeight), display: true)
        }
        drawerPanel?.orderFrontRegardless()
    }
}

private struct ScreenEdgeTabView: View {
    let controller: ScreenEdgeHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?

    var body: some View {
        let isLeft = controller.placement.isLeftEdge
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isLeft ? 0 : 16,
            bottomLeadingRadius: isLeft ? 0 : 16,
            bottomTrailingRadius: isLeft ? 16 : 0,
            topTrailingRadius: isLeft ? 16 : 0,
            style: .continuous
        )

        VStack(spacing: 16) {
            // 1. Builder's Focus / Quota Flame
            Button {
                controller.toggleDrawer()
            } label: {
                PixelFlameIcon(active: quotaMonitor.topFocusNudge != nil || quotaMonitor.focusConfig.isEnabled)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(quotaMonitor.topFocusNudge?.headline ?? "Open Tokenly Edge HUD")

            // 2. Keep-Awake Companion Mascot
            Button {
                if let wake = wakeController {
                    if wake.mode == .off {
                        wake.enableSmartAuto()
                    } else {
                        wake.turnOff()
                    }
                }
            } label: {
                PixelCatIcon(active: wakeController?.isAssertionHeld == true)
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.plain)
            .help(wakeController?.evaluation.reason ?? "Toggle Agent Keep-Awake")

            // 3. Expand / Quick Drawer
            Button {
                controller.toggleDrawer()
            } label: {
                Image(systemName: controller.isDrawerExpanded ? "xmark" : "plus")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(white: 0.72))
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.plain)
            .help(controller.isDrawerExpanded ? "Close Edge HUD" : "Expand Edge HUD")
        }
        .padding(.vertical, 16)
        .frame(width: 54, height: 148)
        .background(Color(hex: 0x111318).opacity(0.95), in: shape)
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct PixelFlameIcon: View {
    let active: Bool

    var body: some View {
        Canvas { context, size in
            let cols = 9
            let rows = 10
            let cell = min(size.width / CGFloat(cols), size.height / CGFloat(rows))
            let ox = (size.width - cell * CGFloat(cols)) / 2
            let oy = (size.height - cell * CGFloat(rows)) / 2

            let pattern = [
                "....X....",
                "...XXX...",
                "...XXX...",
                "..XXXXX..",
                ".XXXXXXX.",
                ".XX.X.XX.",
                "XXX.X.XXX",
                "XXX.X.XXX",
                ".XXXXXXX.",
                "..XXXXX..",
            ]
            let color = active ? Color(hex: 0xF5B014) : Color(hex: 0x8E96A4)
            for (r, line) in pattern.enumerated() {
                for (c, ch) in line.enumerated() where ch == "X" {
                    let rect = CGRect(
                        x: ox + CGFloat(c) * cell,
                        y: oy + CGFloat(r) * cell,
                        width: cell,
                        height: cell
                    )
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
    }
}

private struct PixelCatIcon: View {
    let active: Bool

    var body: some View {
        Canvas { context, size in
            let cols = 9
            let rows = 8
            let cell = min(size.width / CGFloat(cols), size.height / CGFloat(rows))
            let ox = (size.width - cell * CGFloat(cols)) / 2
            let oy = (size.height - cell * CGFloat(rows)) / 2

            let pattern = [
                ".X.....X.",
                ".XX...XX.",
                ".XXXXXXX.",
                "XXXXXXXXX",
                "XX.XXX.XX",
                "XXXXXXXXX",
                ".XXXXXXX.",
                "..XXXXX..",
            ]
            let color = active ? Color(hex: 0x86EFAC) : Color(hex: 0xB8C1CE)
            for (r, line) in pattern.enumerated() {
                for (c, ch) in line.enumerated() where ch == "X" {
                    let rect = CGRect(
                        x: ox + CGFloat(c) * cell,
                        y: oy + CGFloat(r) * cell,
                        width: cell,
                        height: cell
                    )
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
    }
}

private struct ScreenEdgeDrawerView: View {
    let controller: ScreenEdgeHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?
    let onOpenPage: (SidebarPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tokenly Edge HUD")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Spacer()
                Button {
                    controller.placement = controller.placement == .leftEdge ? .rightEdge : .leftEdge
                } label: {
                    Image(systemName: controller.placement.isLeftEdge ? "arrow.right.to.line" : "arrow.left.to.line")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Dock to opposite screen edge")

                Button {
                    controller.closeDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }
                .buttonStyle(.plain)
            }

            if let wake = wakeController {
                HStack(spacing: 8) {
                    Button {
                        if wake.mode == .off { wake.enableSmartAuto() } else { wake.turnOff() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: wake.isAssertionHeld ? "bolt.fill" : "cup.and.saucer")
                                .foregroundStyle(wake.isAssertionHeld ? TokenlyPalette.green : TokenlyPalette.textSecondary)
                            Text(wake.isAssertionHeld ? "Awake Active" : (wake.mode == .off ? "Keep-Awake Off" : "Keep-Awake Auto"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .tokenlyControlSurface()
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if !wake.activeProcesses.isEmpty {
                        Text(wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.greenText)
                            .lineLimit(1)
                    }
                }
            }

            if let nudge = quotaMonitor.topFocusNudge {
                Button {
                    onOpenPage(.providers)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(TokenlyPalette.amber)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(nudge.headline)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .lineLimit(1)
                            Text("\(nudge.provider.quotaName) · \(Int(nudge.remainingPercent.rounded()))% left")
                                .font(.system(size: 10.5))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(TokenlyPalette.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                QuotaPanel(monitor: quotaMonitor, selectedAgent: .constant(nil))
            }

            Divider().overlay(TokenlyPalette.divider)

            HStack {
                Button("Dashboard") { onOpenPage(.overview) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.greenText)
                Spacer()
                Button("Widgets") { onOpenPage(.widgets) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                Spacer()
                Button("Settings") { onOpenPage(.settings) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }
        }
        .padding(14)
        .frame(width: 336, height: 430)
        .background(TokenlyPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TokenlyPalette.border, lineWidth: 1)
        )
    }
}
