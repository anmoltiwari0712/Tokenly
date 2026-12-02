import AppKit
import SwiftUI

@MainActor
@Observable
final class NotchHUDController {
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "hudNotchEnabled")
            handleConfigChange()
        }
    }

    var autoHide: Bool {
        didSet {
            UserDefaults.standard.set(autoHide, forKey: "hudNotchAutoHide")
            if !autoHide {
                isPinned = false
                revealPill()
            } else {
                scheduleHideIfPointerOutside(immediate: false)
            }
        }
    }

    private(set) var isRevealed = false
    private(set) var isExpanded = false
    var isPinned = false {
        didSet {
            if !isPinned && autoHide {
                scheduleHideIfPointerOutside(immediate: false)
            }
        }
    }

    @ObservationIgnored private var islandPanel: NSPanel?
    @ObservationIgnored private var flyoutPanel: NSPanel?
    @ObservationIgnored private weak var quotaMonitor: QuotaMonitor?
    @ObservationIgnored private weak var wakeController: AgentWakeController?
    @ObservationIgnored private var onOpenPage: ((SidebarPage) -> Void)?
    @ObservationIgnored private var globalMonitor: Any?
    @ObservationIgnored private var localMonitor: Any?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var expandTask: Task<Void, Never>?
    @ObservationIgnored private var leavePollTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.object(forKey: "hudNotchEnabled") as? Bool ?? true
        self.autoHide = defaults.object(forKey: "hudNotchAutoHide") as? Bool ?? true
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
        startMonitoring()
        handleConfigChange()
    }

    func previewNotch() {
        if !isEnabled { isEnabled = true }
        revealPill()
        isExpanded = true
        syncFlyout(animateIn: true)
        scheduleHideIfPointerOutside(immediate: false)
    }

    func hoverPill(_ hovering: Bool) {
        if hovering {
            hideTask?.cancel()
            hideTask = nil
            expandTask?.cancel()
            expandTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                guard let self, self.isRevealed else { return }
                if !self.isExpanded {
                    self.isExpanded = true
                    self.syncFlyout(animateIn: true)
                }
            }
        }
    }

    func toggleExpanded() {
        isExpanded.toggle()
        if isExpanded && !isRevealed {
            revealPill()
        } else {
            syncFlyout(animateIn: isExpanded)
        }
    }

    func closeExpanded() {
        guard isExpanded else { return }
        isExpanded = false
        syncFlyout(animateIn: false)
        scheduleHideIfPointerOutside(immediate: false)
    }

    private func handleConfigChange() {
        guard isEnabled, quotaMonitor != nil else {
            hideImmediately()
            return
        }
        if !autoHide || isPinned {
            revealPill()
        } else if isRevealed {
            positionIsland(on: activeScreen())
            syncFlyout(animateIn: false)
        }
    }

    private func startMonitoring() {
        guard globalMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluatePointer()
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.evaluatePointer()
            }
            return event
        }
    }

    private func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private func notchSpec(for screen: NSScreen) -> (hasNotch: Bool, notchWidth: CGFloat, pillHeight: CGFloat, pillWidth: CGFloat) {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            let gap = right.minX - left.maxX
            let h = max(32, screen.safeAreaInsets.top)
            return (true, gap, h, gap + 104)
        }
        return (false, 0, 32, 224)
    }

    private func evaluatePointer() {
        guard isEnabled, quotaMonitor != nil else { return }
        let mouse = NSEvent.mouseLocation
        let screen = activeScreen()
        let spec = notchSpec(for: screen)

        let triggerHalfWidth = spec.pillWidth / 2 + 24
        let triggerMinY = spec.hasNotch
            ? (screen.frame.maxY - spec.pillHeight - 10)
            : (screen.visibleFrame.maxY - spec.pillHeight - 16)
        let triggerMaxY = screen.frame.maxY

        let hitsTrigger = abs(mouse.x - screen.frame.midX) <= triggerHalfWidth
            && mouse.y >= triggerMinY && mouse.y <= triggerMaxY

        if hitsTrigger {
            revealPill(on: screen)
            return
        }

        guard isRevealed else { return }
        if isPointerInsideHUD(mouse) {
            hideTask?.cancel()
            hideTask = nil
        } else if autoHide && !isPinned {
            scheduleHideIfPointerOutside(immediate: false)
        }
    }

    private func isPointerInsideHUD(_ mouse: NSPoint) -> Bool {
        if let f = islandPanel?.frame, f.insetBy(dx: -16, dy: -16).contains(mouse) {
            return true
        }
        if isExpanded, let f = flyoutPanel?.frame, f.insetBy(dx: -16, dy: -16).contains(mouse) {
            return true
        }
        return false
    }

    private func revealPill(on screen: NSScreen? = nil) {
        guard isEnabled, quotaMonitor != nil else { return }
        hideTask?.cancel()
        hideTask = nil

        if isRevealed { return }

        ensureIslandPanel()
        let target = screen ?? activeScreen()
        positionIsland(on: target)

        isRevealed = true
        islandPanel?.alphaValue = 0
        islandPanel?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            islandPanel?.animator().alphaValue = 1
        }
        syncFlyout(animateIn: false)
        startLeavePollingIfNeeded()
    }

    private func startLeavePollingIfNeeded() {
        guard leavePollTask == nil else { return }
        leavePollTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isRevealed {
                if self.autoHide && !self.isPinned {
                    let mouse = NSEvent.mouseLocation
                    if !self.isPointerInsideHUD(mouse) && self.hideTask == nil {
                        self.scheduleHideIfPointerOutside(immediate: false)
                    } else if self.isPointerInsideHUD(mouse) {
                        self.hideTask?.cancel()
                        self.hideTask = nil
                    }
                }
                do { try await Task.sleep(for: .milliseconds(220)) } catch { break }
            }
            self?.leavePollTask = nil
        }
    }

    private func scheduleHideIfPointerOutside(immediate: Bool) {
        guard autoHide && !isPinned else { return }
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            if !immediate {
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            }
            guard let self, self.autoHide, !self.isPinned else { return }
            let mouse = NSEvent.mouseLocation
            if !self.isPointerInsideHUD(mouse) {
                self.hideImmediately()
            }
        }
    }

    private func hideImmediately() {
        hideTask?.cancel()
        hideTask = nil
        expandTask?.cancel()
        expandTask = nil
        leavePollTask?.cancel()
        leavePollTask = nil
        isExpanded = false
        isRevealed = false
        flyoutPanel?.orderOut(nil)
        if let islandPanel, islandPanel.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                islandPanel.animator().alphaValue = 0
            } completionHandler: {
                Task { @MainActor in
                    if !self.isRevealed {
                        islandPanel.orderOut(nil)
                    }
                }
            }
        } else {
            islandPanel?.orderOut(nil)
        }
    }

    private func ensureIslandPanel() {
        if islandPanel != nil { return }
        let screen = activeScreen()
        let spec = notchSpec(for: screen)

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: spec.pillWidth, height: spec.pillHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = !spec.hasNotch
        panel.contentView = NSHostingView(
            rootView: NotchIslandBarView(
                controller: self,
                quotaMonitor: quotaMonitor!,
                wakeController: wakeController,
                hasNotch: spec.hasNotch,
                notchWidth: spec.notchWidth
            )
        )
        self.islandPanel = panel
    }

    private func positionIsland(on screen: NSScreen) {
        guard let islandPanel else { return }
        let spec = notchSpec(for: screen)
        let x = screen.frame.midX - spec.pillWidth / 2
        let y = spec.hasNotch
            ? (screen.frame.maxY - spec.pillHeight)
            : (screen.visibleFrame.maxY - spec.pillHeight - 8)
        islandPanel.setFrame(NSRect(x: x, y: y, width: spec.pillWidth, height: spec.pillHeight), display: true)
    }

    private func syncFlyout(animateIn: Bool) {
        guard isRevealed, isExpanded, isEnabled, let quotaMonitor else {
            flyoutPanel?.orderOut(nil)
            return
        }

        let screen = activeScreen()
        let spec = notchSpec(for: screen)
        let portsCount = min(3, wakeController?.listeningPorts.count ?? 0)
        let hasNudge = quotaMonitor.topFocusNudge != nil
        let width: CGFloat = 352
        let height: CGFloat = 374 + CGFloat(portsCount * 36) + (hasNudge ? 44 : 0)

        if flyoutPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.contentView = NSHostingView(
                rootView: NotchFlyoutCardView(
                    controller: self,
                    quotaMonitor: quotaMonitor,
                    wakeController: wakeController,
                    hasNotch: spec.hasNotch,
                    onOpenPage: { [weak self] page in
                        self?.closeExpanded()
                        self?.onOpenPage?(page)
                    }
                )
            )
            self.flyoutPanel = panel
        }

        if let barFrame = islandPanel?.frame {
            let x = screen.frame.midX - width / 2
            let y = barFrame.minY - height - (spec.hasNotch ? 2 : 8)
            flyoutPanel?.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }

        if animateIn {
            flyoutPanel?.alphaValue = 0
            flyoutPanel?.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                flyoutPanel?.animator().alphaValue = 1
            }
        } else {
            flyoutPanel?.alphaValue = 1
            flyoutPanel?.orderFrontRegardless()
        }
    }
}

private struct NotchIslandBarView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: NotchHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?
    let hasNotch: Bool
    let notchWidth: CGFloat

    var body: some View {
        let now = quotaMonitor.indicatorDate
        let tightest = quotaMonitor.snapshot.providers
            .compactMap { q -> (ProviderID, Double)? in
                guard let w = q.tightestWindow, let r = q.remaining(for: w, at: now) else { return nil }
                return (q.id, r)
            }
            .min { $0.1 < $1.1 }

        let shape = UnevenRoundedRectangle(
            topLeadingRadius: hasNotch ? 0 : 16,
            bottomLeadingRadius: 16,
            bottomTrailingRadius: 16,
            topTrailingRadius: hasNotch ? 0 : 16,
            style: .continuous
        )

        HStack(spacing: 0) {
            // Left ear: tightest quota brand logo & %
            HStack(spacing: 5) {
                if let (pid, pct) = tightest {
                    let tint = TokenlyAgentId(rawValue: pid.rawValue)?.tint(for: .dark) ?? .white
                    ProviderBrandLogo(provider: pid, color: tint, size: 13)
                    Text("\(Int(pct.rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.92))
                } else {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)

            if hasNotch {
                Spacer()
                    .frame(width: notchWidth)
            }

            // Right ear: Keep-Awake & active agent dot
            HStack(spacing: 6) {
                let held = wakeController?.isAssertionHeld == true
                if quotaMonitor.topFocusNudge != nil {
                    Circle()
                        .fill(Color(hex: 0xD97757))
                        .frame(width: 6, height: 6)
                }
                Image(systemName: held ? "bolt.fill" : "bolt")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(held ? Color(hex: 0x19C37D) : .white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(hasNotch ? Color.black : Color(hex: 0x0E0F11).opacity(0.92), in: shape)
        .overlay(
            shape.strokeBorder(Color.white.opacity(hasNotch ? 0.06 : 0.12), lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            controller.hoverPill(inside)
        }
        .onTapGesture {
            controller.toggleExpanded()
        }
    }
}

private struct NotchFlyoutCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: NotchHUDController
    let quotaMonitor: QuotaMonitor
    let wakeController: AgentWakeController?
    let hasNotch: Bool
    let onOpenPage: (SidebarPage) -> Void

    var body: some View {
        let isDark = colorScheme == .dark || hasNotch
        let cornerShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Now")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isDark ? Color.white.opacity(0.92) : .primary)

                if let wake = wakeController, !wake.activeProcesses.isEmpty {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: 0x19C37D))
                            .frame(width: 5.5, height: 5.5)
                        Text(wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isDark ? Color.white.opacity(0.55) : .secondary)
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
                            .foregroundStyle(wake.isAssertionHeld ? Color(hex: 0x19C37D) : (isDark ? Color.white.opacity(0.55) : .secondary))
                            .frame(width: 24, height: 24)
                            .background((isDark ? Color.white : Color.primary).opacity(wake.isAssertionHeld ? 0.14 : 0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(wake.evaluation.reason)
                }

                Button {
                    quotaMonitor.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(quotaMonitor.isRefreshing ? Color(hex: 0x19C37D) : (isDark ? Color.white.opacity(0.55) : .secondary))
                        .frame(width: 24, height: 24)
                        .background((isDark ? Color.white : Color.primary).opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(quotaMonitor.isRefreshing)

                Button {
                    controller.isPinned.toggle()
                } label: {
                    Image(systemName: controller.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(controller.isPinned ? (isDark ? .white : .primary) : (isDark ? Color.white.opacity(0.55) : .secondary))
                        .frame(width: 24, height: 24)
                        .background((isDark ? Color.white : Color.primary).opacity(controller.isPinned ? 0.14 : 0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }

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
                            .foregroundStyle(isDark ? .white.opacity(0.92) : .primary)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Int(nudge.remainingPercent.rounded()))% left")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(hex: 0xE88565))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0xD97757).opacity(0.18), Color.clear],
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

            VStack(spacing: 7) {
                ForEach(ProviderID.allCases, id: \.self) { provider in
                    let tint = TokenlyAgentId(rawValue: provider.rawValue)?.tint(for: isDark ? .dark : .light) ?? Color.accentColor
                    let isRunning = wakeController?.activeProcesses.contains(provider) == true
                    CompactProviderMeterRow(
                        provider: provider,
                        quota: quotaMonitor.snapshot.quota(for: provider),
                        now: quotaMonitor.indicatorDate,
                        tint: tint,
                        isHighlighted: isRunning
                    )
                }
            }

            if let wake = wakeController, !wake.listeningPorts.isEmpty {
                DevPortsStripView(wakeController: wake, onAction: { controller.closeExpanded() })
            }

            Spacer(minLength: 0)

            HStack(spacing: 14) {
                Button("Dashboard") { onOpenPage(.overview) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isDark ? .white.opacity(0.92) : .primary)

                Button("Widgets") { onOpenPage(.widgets) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isDark ? .white.opacity(0.55) : .secondary)

                Spacer()

                Button("Settings") { onOpenPage(.settings) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isDark ? .white.opacity(0.55) : .secondary)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 352)
        .background {
            ZStack {
                FrostedSurfaceEffect(material: .hudWindow)
                (isDark ? Color(hex: 0x0C0D0F).opacity(0.92) : Color.white.opacity(0.88))
            }
            .clipShape(cornerShape)
        }
        .overlay(
            cornerShape.strokeBorder(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08), lineWidth: 0.75)
        )
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}
