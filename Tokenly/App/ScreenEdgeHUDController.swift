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
    var showMenuBarExtra: Bool {
        didSet {
            UserDefaults.standard.set(showMenuBarExtra, forKey: "hudShowMenuBar")
        }
    }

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

    init() {
        let defaults = UserDefaults.standard
        self.showMenuBarExtra = defaults.object(forKey: "hudShowMenuBar") as? Bool ?? true
        self.leftEdgeEnabled = defaults.object(forKey: "hudLeftEdgeEnabled") as? Bool ?? false
        self.rightEdgeEnabled = defaults.object(forKey: "hudRightEdgeEnabled") as? Bool ?? true
        self.edgeAutoHide = defaults.object(forKey: "hudEdgeAutoHide") as? Bool ?? true
    }

    func configure(
        quotaMonitor: QuotaMonitor,
        wakeController: AgentWakeController,
        onOpenPage: @escaping (SidebarPage) -> Void
    ) {
        self.quotaMonitor = quotaMonitor
        self.wakeController = wakeController
        self.onOpenPage = onOpenPage
        startEdgeMonitoring()
        handlePlacementChange()
    }

    func toggleDrawer() {
        isDrawerExpanded.toggle()
        if isDrawerExpanded && !isRevealed {
            reveal(side: preferredEdge)
        } else {
            syncDrawer()
        }
    }

    func closeDrawer() {
        guard isDrawerExpanded else { return }
        isDrawerExpanded = false
        syncDrawer()
        scheduleHideIfCursorOutside(immediate: false)
    }

    func previewEdgeDock() {
        reveal(side: preferredEdge)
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
            syncDrawer()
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
        let triggerBand = (visible.midY - 210)...(visible.midY + 210)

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
        if let tabFrame = tabPanel?.frame, tabFrame.insetBy(dx: -16, dy: -16).contains(mouse) {
            return true
        }
        if isDrawerExpanded,
           let drawerFrame = drawerPanel?.frame,
           drawerFrame.insetBy(dx: -16, dy: -16).contains(mouse) {
            return true
        }
        return false
    }

    private func reveal(side: EdgeSide, on screen: NSScreen? = nil) {
        guard anyEdgeEnabled, quotaMonitor != nil else { return }
        hideTask?.cancel()
        hideTask = nil

        if activeEdge != side {
            activeEdge = side
            isDrawerExpanded = false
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

        syncDrawer()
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
                    try await Task.sleep(for: .milliseconds(420))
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
        leavePollTask?.cancel()
        leavePollTask = nil
        isDrawerExpanded = false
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
        let pillWidth: CGFloat = 54
        let pillHeight: CGFloat = 258

        if let tabPanel {
            tabPanel.contentView = NSHostingView(
                rootView: ScreenEdgeMeterPill(
                    controller: self,
                    quotaMonitor: quotaMonitor!,
                    wakeController: wakeController
                )
            )
            return
        }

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
        let height: CGFloat = 258
        let x = activeEdge.isLeft ? full.minX : (full.maxX - width)
        let y = frame.midY - (height / 2)
        tabPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func syncDrawer() {
        guard isRevealed, isDrawerExpanded, anyEdgeEnabled, let quotaMonitor else {
            drawerPanel?.orderOut(nil)
            return
        }

        let drawerWidth: CGFloat = 316
        let drawerHeight: CGFloat = 382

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

        if let tabFrame = tabPanel?.frame {
            let screen = screenForCurrentCursor()
            let x = activeEdge.isLeft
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

// MARK: - Docked Edge Meter Pill

private struct ScreenEdgeMeterPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: ScreenEdgeHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?

    var body: some View {
        let isLeft = controller.activeEdge.isLeft
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isLeft ? 0 : 16,
            bottomLeadingRadius: isLeft ? 0 : 16,
            bottomTrailingRadius: isLeft ? 16 : 0,
            topTrailingRadius: isLeft ? 16 : 0,
            style: .continuous
        )
        let now = quotaMonitor.indicatorDate

        VStack(spacing: 10) {
            // 4 provider brand meters with live remaining percentages
            VStack(spacing: 8) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    let quota = quotaMonitor.snapshot.quota(for: provider)
                    let tightest = quota?.tightestWindow
                    let remaining = quota?.remaining(for: tightest, at: now)
                    let brandColor = TokenlyAgentId(rawValue: provider.rawValue)?.tint(for: colorScheme) ?? Color.accentColor
                    let isRunning = wakeController?.activeProcesses.contains(provider) == true

                    Button {
                        controller.toggleDrawer()
                    } label: {
                        EdgeProviderRing(
                            provider: provider,
                            remainingPercent: remaining,
                            brandColor: brandColor,
                            isRunning: isRunning
                        )
                    }
                    .buttonStyle(.plain)
                    .help(tooltip(for: provider, remaining: remaining, windowTitle: tightest?.title))
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 24, height: 1)

            // 1-click Keep-Awake utility toggle
            Button {
                if let wake = wakeController {
                    if wake.mode == .off { wake.enableSmartAuto() } else { wake.turnOff() }
                }
            } label: {
                let held = wakeController?.isAssertionHeld == true
                let autoOn = wakeController?.mode != .off
                Image(systemName: held ? "bolt.fill" : (autoOn ? "bolt" : "moon.zzz"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(held ? Color(hex: 0x19C37D) : (autoOn ? Color.primary : Color.secondary))
                    .frame(width: 28, height: 24)
                    .background(
                        (held ? Color(hex: 0x19C37D).opacity(0.16) : Color.primary.opacity(0.06)),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .help(wakeController?.evaluation.reason ?? "Toggle Agent Keep-Awake")

            // Expand / collapse flyout + Focus alert dot
            Button {
                controller.toggleDrawer()
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: chevronName(isLeft: isLeft, expanded: controller.isDrawerExpanded))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 20)

                    if quotaMonitor.topFocusNudge != nil {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                            .offset(x: -1, y: 1)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(controller.isDrawerExpanded ? "Collapse pending limits" : "Expand pending limits")
        }
        .padding(.vertical, 12)
        .frame(width: 54, height: 258)
        .background {
            FrostedSurfaceEffect(material: .hudWindow)
                .clipShape(shape)
        }
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }

    private func chevronName(isLeft: Bool, expanded: Bool) -> String {
        if isLeft {
            return expanded ? "chevron.left" : "chevron.right"
        }
        return expanded ? "chevron.right" : "chevron.left"
    }

    private func tooltip(for provider: ProviderID, remaining: Double?, windowTitle: String?) -> String {
        guard let remaining else { return "\(provider.quotaName): No live quota observation" }
        let suffix = windowTitle.map { " (\($0))" } ?? ""
        return "\(provider.quotaName): \(Int(remaining.rounded()))% remaining\(suffix)"
    }
}

private struct EdgeProviderRing: View {
    let provider: ProviderID
    let remainingPercent: Double?
    let brandColor: Color
    let isRunning: Bool

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.12), lineWidth: 2.5)

                if let remainingPercent {
                    Circle()
                        .trim(from: 0, to: min(1, max(0, remainingPercent / 100)))
                        .stroke(brandColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }

                ProviderBrandLogo(
                    provider: provider,
                    color: remainingPercent == nil ? Color.secondary.opacity(0.55) : brandColor,
                    size: 12
                )
            }
            .frame(width: 26, height: 26)
            .overlay(alignment: .bottomTrailing) {
                if isRunning {
                    Circle()
                        .fill(Color(hex: 0x19C37D))
                        .frame(width: 6, height: 6)
                        .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1))
                }
            }

            Text(remainingPercent.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(percentTint(remainingPercent))
        }
    }

    private func percentTint(_ value: Double?) -> Color {
        guard let value else { return Color.secondary.opacity(0.6) }
        if value <= 10 { return .red }
        if value <= 25 { return .orange }
        return .secondary
    }
}

// MARK: - Expandable Pending-Limits Flyout

private struct ScreenEdgeFlyoutView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: ScreenEdgeHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?
    let onOpenPage: (SidebarPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Text("Pending Limits")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    quotaMonitor.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(quotaMonitor.isRefreshing ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(quotaMonitor.isRefreshing)
                .help("Refresh quotas")

                Button {
                    controller.isPinned.toggle()
                } label: {
                    Image(systemName: controller.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(controller.isPinned ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(controller.isPinned ? "Unpin HUD (resume auto-hide)" : "Pin HUD open")

                Button {
                    controller.closeDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // Compact Keep-Awake & Active Agents strip
            if let wake = wakeController {
                HStack(spacing: 8) {
                    Button {
                        if wake.mode == .off { wake.enableSmartAuto() } else { wake.turnOff() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: wake.isAssertionHeld ? "bolt.fill" : "bolt")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(wake.isAssertionHeld ? Color(hex: 0x19C37D) : Color.secondary)
                            Text(wake.isAssertionHeld ? "Keep-Awake Active" : (wake.mode == .off ? "Keep-Awake Off" : "Auto Standby"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            (wake.isAssertionHeld ? Color(hex: 0x19C37D).opacity(0.16) : Color.primary.opacity(0.07)),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if !wake.activeProcesses.isEmpty {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: 0x19C37D))
                                .frame(width: 6, height: 6)
                            Text(wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            // Optional Builder's Focus Nudge
            if let nudge = quotaMonitor.topFocusNudge {
                Button {
                    onOpenPage(.providers)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.orange)
                        Text("\(nudge.provider.quotaName) · \(Int(nudge.remainingPercent.rounded()))% expiring soon")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            // Compact 4-provider pending limit meters with brand logos & colors
            VStack(spacing: 7) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    CompactProviderMeterRow(
                        provider: provider,
                        quota: quotaMonitor.snapshot.quota(for: provider),
                        now: quotaMonitor.indicatorDate,
                        tint: TokenlyAgentId(rawValue: provider.rawValue)?.tint(for: colorScheme) ?? Color.accentColor
                    )
                }
            }

            Spacer(minLength: 0)

            Divider().overlay(Color.primary.opacity(0.08))

            // Footer navigation
            HStack {
                Button("Dashboard") { onOpenPage(.overview) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Spacer()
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
        }
        .padding(14)
        .frame(width: 316, height: 382)
        .background {
            FrostedSurfaceEffect(material: .hudWindow)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }
}

struct CompactProviderMeterRow: View {
    let provider: ProviderID
    let quota: ProviderQuota?
    let now: Date
    let tint: Color

    var body: some View {
        let windows = Array((quota?.windows ?? []).prefix(2))
        let tightest = quota?.tightestWindow
        let tightestRemaining = quota?.remaining(for: tightest, at: now)

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                ProviderBrandLogo(
                    provider: provider,
                    color: tightestRemaining == nil ? tint.opacity(0.55) : tint,
                    size: 13
                )
                .frame(width: 18, height: 18)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                Text(provider.quotaName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                if let reset = tightest?.resetsAt, reset > now, tightestRemaining != nil {
                    Text(countdownLabel(from: now, to: reset))
                        .font(.system(size: 10.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Text(tightestRemaining.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? "—")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(percentColor(tightestRemaining))
            }

            if windows.isEmpty {
                Text("No live observation yet")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 8) {
                    ForEach(windows) { window in
                        let rem = quota?.remaining(for: window, at: now)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(shortWindowTitle(window))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(rem.map { "\(Int($0.rounded()))%" } ?? "—")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                Capsule()
                                    .fill(Color.primary.opacity(0.1))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(rem == nil ? .clear : tint)
                                            .frame(width: geo.size.width * min(1, max(0, (rem ?? 0) / 100)))
                                    }
                            }
                            .frame(height: 4)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func shortWindowTitle(_ window: QuotaWindow) -> String {
        if let mins = window.durationMinutes {
            if mins == 300 { return "5h" }
            if mins == 10_080 { return "Weekly" }
            if mins.isMultiple(of: 60) { return "\(mins / 60)h" }
        }
        if let scope = window.scope, !scope.isEmpty {
            return scope
        }
        return window.title
    }

    private func percentColor(_ value: Double?) -> Color {
        guard let value else { return .secondary }
        if value <= 10 { return .red }
        if value <= 25 { return .orange }
        return .primary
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
