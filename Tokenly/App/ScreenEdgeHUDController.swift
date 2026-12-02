import AppKit
import SwiftUI

enum EdgeSide: String, Codable, Sendable {
    case left
    case right

    var isLeft: Bool { self == .left }
}

struct FrostedSurfaceEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

@MainActor
@Observable
final class ScreenEdgeHUDController {
    var leftEdgeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(leftEdgeEnabled, forKey: "hudLeftEdgeEnabled")
            handlePlacementChange()
        }
    }

    var rightEdgeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(rightEdgeEnabled, forKey: "hudRightEdgeEnabled")
            handlePlacementChange()
        }
    }

    var edgeAutoHide: Bool {
        didSet {
            UserDefaults.standard.set(edgeAutoHide, forKey: "hudEdgeAutoHide")
            if !edgeAutoHide {
                isPinned = false
                revealPreferredPinnedEdge()
            } else {
                scheduleHideIfCursorOutside(immediate: false)
            }
        }
    }

    private(set) var activeEdge: EdgeSide = .right
    private(set) var isRevealed = false
    private(set) var isDrawerExpanded = false
    private(set) var hoveredProvider: ProviderID? = nil
    var isPinned = false {
        didSet {
            if !isPinned && edgeAutoHide {
                scheduleHideIfCursorOutside(immediate: false)
            }
        }
    }

    @ObservationIgnored private var tabPanel: NSPanel?
    @ObservationIgnored private var drawerPanel: NSPanel?
    @ObservationIgnored private weak var quotaMonitor: QuotaMonitor?
    @ObservationIgnored private weak var wakeController: AgentWakeController?
    @ObservationIgnored private var onOpenPage: ((SidebarPage) -> Void)?
    @ObservationIgnored private var globalMouseMonitor: Any?
    @ObservationIgnored private var localMouseMonitor: Any?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var leavePollTask: Task<Void, Never>?
    @ObservationIgnored private var drawerHoverTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        self.leftEdgeEnabled = defaults.object(forKey: "hudLeftEdgeEnabled") as? Bool ?? false
        self.rightEdgeEnabled = defaults.object(forKey: "hudRightEdgeEnabled") as? Bool ?? true
        self.edgeAutoHide = defaults.object(forKey: "hudEdgeAutoHide") as? Bool ?? true
    }

    func configure(
        quotaMonitor: QuotaMonitor,
        wakeController: AgentWakeController,
        onOpenPage: @escaping (SidebarPage) -> Void
    ) {
        if self.quotaMonitor === quotaMonitor && self.wakeController === wakeController {
            self.onOpenPage = onOpenPage
            return
        }
        self.quotaMonitor = quotaMonitor
        self.wakeController = wakeController
        self.onOpenPage = onOpenPage
        startEdgeMonitoring()
        handlePlacementChange()
    }

    func hoverProvider(_ provider: ProviderID, hovering: Bool) {
        if hovering {
            hoveredProvider = provider
            hideTask?.cancel()
            hideTask = nil
            drawerHoverTask?.cancel()
            drawerHoverTask = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(70))
                } catch {
                    return
                }
                guard let self, self.isRevealed else { return }
                if !self.isDrawerExpanded {
                    self.isDrawerExpanded = true
                    self.syncDrawer(animateIn: true)
                }
            }
        } else if hoveredProvider == provider {
            hoveredProvider = nil
        }
    }

    func toggleDrawer() {
        isDrawerExpanded.toggle()
        if isDrawerExpanded && !isRevealed {
            reveal(side: preferredEdge)
        } else {
            syncDrawer(animateIn: isDrawerExpanded)
        }
    }

    func closeDrawer() {
        guard isDrawerExpanded else { return }
        isDrawerExpanded = false
        hoveredProvider = nil
        syncDrawer(animateIn: false)
        scheduleHideIfCursorOutside(immediate: false)
    }

    func previewEdgeDock() {
        reveal(side: preferredEdge)
        isDrawerExpanded = true
        syncDrawer(animateIn: true)
        scheduleHideIfCursorOutside(immediate: false)
    }

    private var preferredEdge: EdgeSide {
        if rightEdgeEnabled { return .right }
        return .left
    }

    private var anyEdgeEnabled: Bool {
        leftEdgeEnabled || rightEdgeEnabled
    }

    private func handlePlacementChange() {
        guard anyEdgeEnabled else {
            hideImmediately()
            return
        }
        if !leftEdgeEnabled && activeEdge == .left {
            activeEdge = .right
        } else if !rightEdgeEnabled && activeEdge == .right {
            activeEdge = .left
        }

        if !edgeAutoHide || isPinned {
            reveal(side: preferredEdge)
        } else if isRevealed {
            positionTabPanel(on: screenForCurrentCursor())
            syncDrawer(animateIn: false)
        }
    }

    private func revealPreferredPinnedEdge() {
        guard anyEdgeEnabled else { return }
        reveal(side: preferredEdge)
    }

    private func startEdgeMonitoring() {
        guard globalMouseMonitor == nil else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluatePointerLocation()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.evaluatePointerLocation()
            }
            return event
        }
    }

    private func screenForCurrentCursor() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private func evaluatePointerLocation() {
        guard anyEdgeEnabled, quotaMonitor != nil else { return }
        let mouse = NSEvent.mouseLocation
        let screen = screenForCurrentCursor()
        let frame = screen.frame
        let visible = screen.visibleFrame
        let triggerBand = (visible.midY - 200)...(visible.midY + 200)

        let hitsLeft = leftEdgeEnabled
            && mouse.x <= frame.minX + 6
            && triggerBand.contains(mouse.y)
        let hitsRight = rightEdgeEnabled
            && mouse.x >= frame.maxX - 6
            && triggerBand.contains(mouse.y)

        if hitsLeft {
            reveal(side: .left, on: screen)
            return
        }
        if hitsRight {
            reveal(side: .right, on: screen)
            return
        }

        guard isRevealed else { return }
        if isPointerInsideHUD(mouse) {
            hideTask?.cancel()
            hideTask = nil
        } else if edgeAutoHide && !isPinned {
            scheduleHideIfCursorOutside(immediate: false)
        }
    }

    private func isPointerInsideHUD(_ mouse: NSPoint) -> Bool {
        if let tabFrame = tabPanel?.frame, tabFrame.insetBy(dx: -18, dy: -16).contains(mouse) {
            return true
        }
        if isDrawerExpanded,
           let drawerFrame = drawerPanel?.frame,
           drawerFrame.insetBy(dx: -18, dy: -16).contains(mouse) {
            return true
        }
        return false
    }

    private func reveal(side: EdgeSide, on screen: NSScreen? = nil) {
        guard anyEdgeEnabled, quotaMonitor != nil else { return }
        hideTask?.cancel()
        hideTask = nil

        let edgeChanged = activeEdge != side
        if edgeChanged {
            activeEdge = side
            isDrawerExpanded = false
            hoveredProvider = nil
        }

        if isRevealed && !edgeChanged {
            return
        }

        ensureTabPanel()
        let targetScreen = screen ?? screenForCurrentCursor()
        positionTabPanel(on: targetScreen)

        if !isRevealed {
            isRevealed = true
            tabPanel?.alphaValue = 0
            tabPanel?.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                tabPanel?.animator().alphaValue = 1
            }
        } else {
            tabPanel?.alphaValue = 1
            tabPanel?.orderFrontRegardless()
        }

        syncDrawer(animateIn: false)
        startLeavePollingIfNeeded()
    }

    private func startLeavePollingIfNeeded() {
        guard leavePollTask == nil else { return }
        leavePollTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isRevealed {
                if self.edgeAutoHide && !self.isPinned {
                    let mouse = NSEvent.mouseLocation
                    if !self.isPointerInsideHUD(mouse) && self.hideTask == nil {
                        self.scheduleHideIfCursorOutside(immediate: false)
                    } else if self.isPointerInsideHUD(mouse) {
                        self.hideTask?.cancel()
                        self.hideTask = nil
                    }
                }
                do {
                    try await Task.sleep(for: .milliseconds(220))
                } catch {
                    break
                }
            }
            self?.leavePollTask = nil
        }
    }

    private func scheduleHideIfCursorOutside(immediate: Bool) {
        guard edgeAutoHide && !isPinned else { return }
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            if !immediate {
                do {
                    try await Task.sleep(for: .milliseconds(450))
                } catch {
                    return
                }
            }
            guard let self, self.edgeAutoHide, !self.isPinned else { return }
            let mouse = NSEvent.mouseLocation
            if !self.isPointerInsideHUD(mouse) {
                self.hideImmediately()
            }
        }
    }

    private func hideImmediately() {
        hideTask?.cancel()
        hideTask = nil
        drawerHoverTask?.cancel()
        drawerHoverTask = nil
        leavePollTask?.cancel()
        leavePollTask = nil
        isDrawerExpanded = false
        hoveredProvider = nil
        isRevealed = false
        drawerPanel?.orderOut(nil)
        if let tabPanel, tabPanel.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                tabPanel.animator().alphaValue = 0
            } completionHandler: {
                Task { @MainActor in
                    if !self.isRevealed {
                        tabPanel.orderOut(nil)
                    }
                }
            }
        } else {
            tabPanel?.orderOut(nil)
        }
    }

    private func ensureTabPanel() {
        if tabPanel != nil { return }
        let pillWidth: CGFloat = 54
        let pillHeight: CGFloat = 244

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: pillWidth, height: pillHeight),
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
            rootView: ScreenEdgeMeterPill(
                controller: self,
                quotaMonitor: quotaMonitor!,
                wakeController: wakeController
            )
        )
        self.tabPanel = panel
    }

    private func positionTabPanel(on screen: NSScreen) {
        guard let tabPanel else { return }
        let frame = screen.visibleFrame
        let full = screen.frame
        let width: CGFloat = 54
        let height: CGFloat = 244
        let edgeInset: CGFloat = 10
        let x = activeEdge.isLeft ? (full.minX + edgeInset) : (full.maxX - width - edgeInset)
        let y = frame.midY - (height / 2)
        tabPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func syncDrawer(animateIn: Bool) {
        guard isRevealed, isDrawerExpanded, anyEdgeEnabled, let quotaMonitor else {
            drawerPanel?.orderOut(nil)
            return
        }

        let portsCount = min(3, wakeController?.listeningPorts.count ?? 0)
        let hasNudge = quotaMonitor.topFocusNudge != nil
        let drawerWidth: CGFloat = 336
        let drawerHeight: CGFloat = 372 + CGFloat(portsCount * 36) + (hasNudge ? 44 : 0)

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
            panel.contentView = NSHostingView(
                rootView: ScreenEdgeFlyoutView(
                    controller: self,
                    quotaMonitor: quotaMonitor,
                    wakeController: wakeController,
                    onOpenPage: { [weak self] page in
                        self?.closeDrawer()
                        self?.onOpenPage?(page)
                    }
                )
            )
            self.drawerPanel = panel
        }

        if let tabFrame = tabPanel?.frame {
            let screen = screenForCurrentCursor()
            let x = activeEdge.isLeft
                ? tabFrame.maxX + 10
                : tabFrame.minX - drawerWidth - 10
            let clampedY = min(
                max(screen.visibleFrame.minY + 12, tabFrame.midY - drawerHeight / 2),
                screen.visibleFrame.maxY - drawerHeight - 12
            )
            drawerPanel?.setFrame(NSRect(x: x, y: clampedY, width: drawerWidth, height: drawerHeight), display: true)
        }

        if animateIn {
            drawerPanel?.alphaValue = 0
            drawerPanel?.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                drawerPanel?.animator().alphaValue = 1
            }
        } else {
            drawerPanel?.alphaValue = 1
            drawerPanel?.orderFrontRegardless()
        }
    }
}

// MARK: - Obsidian Glass Screen-Edge Pill (Zero Bottom Chevron)

private struct ScreenEdgeMeterPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: ScreenEdgeHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?

    var body: some View {
        let now = quotaMonitor.indicatorDate
        let isDark = colorScheme == .dark

        VStack(spacing: 11) {
            // 4 Clean Hover-to-Expand Provider Meter Circles
            VStack(spacing: 10) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    let quota = quotaMonitor.snapshot.quota(for: provider)
                    let tightest = quota?.tightestWindow
                    let remaining = quota?.remaining(for: tightest, at: now)
                    let brandColor = TokenlyAgentId(rawValue: provider.rawValue)?.tint(for: colorScheme) ?? Color.accentColor
                    let isRunning = wakeController?.activeProcesses.contains(provider) == true
                    let isHovered = controller.hoveredProvider == provider

                    Button {
                        controller.toggleDrawer()
                    } label: {
                        EdgeProviderCircle(
                            provider: provider,
                            remainingPercent: remaining,
                            brandColor: brandColor,
                            isRunning: isRunning,
                            isHovered: isHovered,
                            isDark: isDark
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        controller.hoverProvider(provider, hovering: inside)
                    }
                }
            }

            Rectangle()
                .fill(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08))
                .frame(width: 20, height: 1)

            // Minimal Keep-Awake Node
            Button {
                if let wake = wakeController {
                    if wake.mode == .off { wake.enableSmartAuto() } else { wake.turnOff() }
                }
            } label: {
                let held = wakeController?.isAssertionHeld == true
                let autoOn = wakeController?.mode != .off
                ZStack(alignment: .topTrailing) {
                    Image(systemName: held ? "bolt.fill" : (autoOn ? "bolt" : "moon.zzz"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            held ? Color(hex: 0x10A37F)
                            : (autoOn ? Color.primary.opacity(0.85) : Color.secondary)
                        )
                        .frame(width: 32, height: 32)
                        .background(
                            held ? Color(hex: 0x19C37D).opacity(0.15) : Color.primary.opacity(0.06),
                            in: Circle()
                        )

                    if quotaMonitor.topFocusNudge != nil {
                        Circle()
                            .fill(Color(hex: 0xD97757))
                            .frame(width: 6, height: 6)
                            .offset(x: -1, y: 1)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(wakeController?.evaluation.reason ?? "Toggle Agent Keep-Awake")
        }
        .padding(.vertical, 16)
        .frame(width: 54, height: 244)
        .background {
            ZStack {
                FrostedSurfaceEffect(material: .hudWindow)
                (isDark ? Color(hex: 0x0F1012).opacity(0.84) : Color.white.opacity(0.78))
            }
            .clipShape(Capsule())
        }
        .overlay(
            Capsule()
                .strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.75)
        )
    }
}

private struct EdgeProviderCircle: View {
    let provider: ProviderID
    let remainingPercent: Double?
    let brandColor: Color
    let isRunning: Bool
    let isHovered: Bool
    let isDark: Bool

    var body: some View {
        ZStack {
            if isHovered {
                Circle()
                    .fill(brandColor.opacity(0.18))
                    .frame(width: 35, height: 35)
            }

            Circle()
                .stroke(isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.09), lineWidth: 2.25)

            if let remainingPercent {
                Circle()
                    .trim(from: 0, to: min(1, max(0, remainingPercent / 100)))
                    .stroke(brandColor, style: StrokeStyle(lineWidth: 2.25, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            ProviderBrandLogo(
                provider: provider,
                color: remainingPercent == nil ? Color.secondary.opacity(0.55) : brandColor,
                size: 14.5
            )
        }
        .frame(width: 32, height: 32)
        .scaleEffect(isHovered ? 1.07 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .overlay(alignment: .bottomTrailing) {
            if isRunning {
                Circle()
                    .fill(Color(hex: 0x19C37D))
                    .frame(width: 6, height: 6)
                    .overlay(Circle().stroke(isDark ? Color(hex: 0x0F1012) : .white, lineWidth: 1.25))
            }
        }
    }
}

// MARK: - Clove-Inspired Obsidian Glass Pending-Limits Flyout

private struct ScreenEdgeFlyoutView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: ScreenEdgeHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?
    let onOpenPage: (SidebarPage) -> Void

    var body: some View {
        let isDark = colorScheme == .dark

        VStack(alignment: .leading, spacing: 10) {
            // Minimal Header
            HStack(spacing: 8) {
                Text("Now")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                if let wake = wakeController, !wake.activeProcesses.isEmpty {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: 0x19C37D))
                            .frame(width: 5.5, height: 5.5)
                        Text(wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let wake = wakeController {
                    Button {
                        if wake.mode == .off { wake.enableSmartAuto() } else { wake.turnOff() }
                    } label: {
                        Image(systemName: wake.isAssertionHeld ? "bolt.fill" : "bolt")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(wake.isAssertionHeld ? Color(hex: 0x10A37F) : .secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(wake.isAssertionHeld ? 0.12 : 0.05), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(wake.evaluation.reason)
                }

                Button {
                    quotaMonitor.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(quotaMonitor.isRefreshing ? Color(hex: 0x10A37F) : .secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.05), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(quotaMonitor.isRefreshing)
                .help("Refresh live quotas")

                Button {
                    controller.isPinned.toggle()
                } label: {
                    Image(systemName: controller.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(controller.isPinned ? .primary : .secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(controller.isPinned ? 0.14 : 0.05), in: Circle())
                }
                .buttonStyle(.plain)
                .help(controller.isPinned ? "Unpin HUD" : "Pin HUD open")
            }

            // Optional Builder's Focus Notice
            if let nudge = quotaMonitor.topFocusNudge {
                Button {
                    onOpenPage(.providers)
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color(hex: 0xD97757))
                            .frame(width: 6, height: 6)
                        Text(nudge.headline)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Int(nudge.remainingPercent.rounded()))% left")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(hex: 0xD97757))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0xD97757).opacity(0.18), Color.primary.opacity(0.02)],
                            startPoint: .bottomLeading,
                            endPoint: .topTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color(hex: 0xD97757).opacity(0.28), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }

            // 4 Clove-Style Provider Limit Cards
            VStack(spacing: 7) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    let brandTint = TokenlyAgentId(rawValue: provider.rawValue)?.tint(for: colorScheme) ?? Color.accentColor
                    let isRunning = wakeController?.activeProcesses.contains(provider) == true
                    CompactProviderMeterRow(
                        provider: provider,
                        quota: quotaMonitor.snapshot.quota(for: provider),
                        now: quotaMonitor.indicatorDate,
                        tint: brandTint,
                        isHighlighted: controller.hoveredProvider == provider || isRunning
                    )
                }
            }

            if let wake = wakeController, !wake.listeningPorts.isEmpty {
                DevPortsStripView(wakeController: wake, onAction: { controller.closeDrawer() })
            }

            Spacer(minLength: 0)

            // Quiet Footer
            HStack(spacing: 14) {
                Button("Dashboard") { onOpenPage(.overview) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)

                Button("Widgets") { onOpenPage(.widgets) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Settings") { onOpenPage(.settings) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 336)
        .background {
            ZStack {
                FrostedSurfaceEffect(material: .hudWindow)
                (isDark ? Color(hex: 0x0E0F11).opacity(0.90) : Color.white.opacity(0.86))
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08), lineWidth: 0.75)
        )
    }
}

struct CompactProviderMeterRow: View {
    let provider: ProviderID
    let quota: ProviderQuota?
    let now: Date
    let tint: Color
    var isHighlighted: Bool = false

    var body: some View {
        let windows = Array((quota?.windows ?? []).prefix(2))
        let tightest = quota?.tightestWindow
        let tightestRemaining = quota?.remaining(for: tightest, at: now)

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                ProviderBrandLogo(
                    provider: provider,
                    color: tightestRemaining == nil ? Color.secondary.opacity(0.55) : tint,
                    size: 14.5
                )
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.quotaName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    if let reset = tightest?.resetsAt, reset > now, tightestRemaining != nil {
                        Text("Resets in \(countdownLabel(from: now, to: reset))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    } else if windows.isEmpty {
                        Text("Awaiting live observation")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.secondary.opacity(0.65))
                    }
                }

                Spacer()

                Text(tightestRemaining.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? "—")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(tightestRemaining == nil ? Color.secondary.opacity(0.65) : .primary)
            }

            if !windows.isEmpty {
                HStack(spacing: 10) {
                    ForEach(windows) { window in
                        let rem = quota?.remaining(for: window, at: now)
                        HStack(spacing: 6) {
                            Text(shortWindowTitle(window))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .fixedSize()

                            GeometryReader { geo in
                                Capsule()
                                    .fill(Color.primary.opacity(0.10))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(rem == nil ? .clear : tint)
                                            .frame(width: geo.size.width * min(1, max(0, (rem ?? 0) / 100)))
                                    }
                            }
                            .frame(height: 3.5)

                            Text(rem.map { "\(Int($0.rounded()))%" } ?? "—")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay {
                    if isHighlighted {
                        LinearGradient(
                            colors: [tint.opacity(0.18), Color.clear],
                            startPoint: .bottomLeading,
                            endPoint: .topTrailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isHighlighted ? tint.opacity(0.32) : Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    private func shortWindowTitle(_ window: QuotaWindow) -> String {
        if let mins = window.durationMinutes {
            if mins == 300 { return "5h" }
            if mins == 10_080 { return "7d" }
            if mins.isMultiple(of: 60) { return "\(mins / 60)h" }
        }
        if let scope = window.scope, !scope.isEmpty {
            return scope
        }
        return window.title
    }

    private func countdownLabel(from start: Date, to end: Date) -> String {
        let secs = max(0, Int(end.timeIntervalSince(start)))
        let d = secs / 86_400
        let h = (secs % 86_400) / 3_600
        let m = (secs % 3_600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(max(1, m))m"
    }
}

struct DevPortsStripView: View {
    let wakeController: AgentWakeController
    var onAction: (() -> Void)? = nil

    var body: some View {
        let visiblePorts = Array(wakeController.listeningPorts.prefix(3))
        VStack(spacing: 5) {
            ForEach(visiblePorts) { entry in
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(hex: 0x19C37D))
                        .frame(width: 5.5, height: 5.5)

                    Text(entry.portLabel)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Text(entry.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button("Open") {
                        wakeController.openPort(entry)
                        onAction?()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())

                    Button {
                        wakeController.stopPort(entry)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Stop process \(entry.pid)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.75)
                )
            }
        }
    }
}
