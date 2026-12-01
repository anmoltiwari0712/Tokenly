import SwiftUI

struct ProvidersView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    @State private var expandedIds: Set<TokenlyAgentId> = []
    @State private var copiedId: TokenlyAgentId? = nil
    private var isRefreshing: Bool { store.quotaMonitor?.isRefreshing == true }

    private var visibleProviders: [ProviderStatus] {
        guard let filter = store.providerExportFilter else { return store.providers }
        return store.providers.filter { $0.id == filter }
    }

    private var visibleResets: [UpcomingResetItem] {
        guard let filter = store.providerExportFilter else { return store.upcomingResets }
        return store.upcomingResets.filter { $0.agentId == filter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Header
            TokenlyHeader {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Provider quotas")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("Allowance windows, live reset timers, and lifetime recorded usage · Last sync \(store.lastRefreshedLabel)")
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }
            } actions: {
                HStack(spacing: 10) {
                    TokenlyAgentMenuPicker(selection: $store.providerExportFilter)

                    Button {
                        store.refreshQuotas()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                                .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: isRefreshing)
                            Text("Refresh live quotas")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(TokenlyPalette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            focusRadarSection

            // 2-Column Provider Cards Grid
            TokenlyCardGrid(minimumColumnWidth: 300) {
                ForEach(visibleProviders) { provider in
                    providerCard(provider)
                }
            }

            // Upcoming Resets Timeline Table
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Upcoming resets")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Next rolling 5-hour and weekly quota replenishment windows")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                    Text("\(visibleResets.count) windows")
                        .font(.system(size: 11.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.textMuted)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)

                Divider().overlay(TokenlyPalette.divider)

                if visibleResets.isEmpty {
                    Text("No upcoming resets reported for this selection.")
                        .font(.callout).foregroundStyle(TokenlyPalette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }

                ForEach(Array(visibleResets.enumerated()), id: \.element.id) { index, item in
                    HStack {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(item.agentId.tint(for: colorScheme))
                                .frame(width: 10, height: 10)
                            Text(item.agentName)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text("·")
                                .foregroundStyle(TokenlyPalette.controlBorder)
                            Text(item.windowLabel)
                                .font(.system(size: 13))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                        }

                        Spacer(minLength: 8)

                        let displayTime = item.countdownSeconds.map {
                            TokenlyFormat.countdown($0)
                        } ?? item.resetText

                        Text(displayTime)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 12.5, weight: item.countdownSeconds != nil ? .semibold : .regular, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(item.countdownSeconds != nil ? TokenlyPalette.indigo : TokenlyPalette.textSecondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

                    if index < visibleResets.count - 1 {
                        Divider().overlay(TokenlyPalette.divider)
                    }
                }
            }
            .tokenlySurface()
        }
    }

    @ViewBuilder
    private func providerCard(_ provider: ProviderStatus) -> some View {
        let swatch = provider.id.tint(for: colorScheme)
        let isExpanded = expandedIds.contains(provider.id)

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            if let pid = ProviderID(rawValue: provider.id.rawValue) {
                                ProviderBrandLogo(provider: pid, color: swatch, size: 14)
                                    .frame(width: 22, height: 22)
                                    .background(swatch.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            } else {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(swatch)
                                    .frame(width: 12, height: 12)
                            }
                            Text(provider.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                        Text(provider.observedAt ?? provider.setupHint ?? "")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }

                    Spacer()

                    if let primary = provider.primaryWindow {
                        VStack(alignment: .trailing, spacing: 2) {
                            let percentage = primary.remainingPct.formatted(.number.precision(.fractionLength(0...1))) + "%"
                            Text(percentage).tokenlyMetricTransition(percentage).fixedSize()
                                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text("remaining")
                                .font(.system(size: 11.5))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                    } else {
                        Text(provider.id == .claudeCode && provider.observedAt == nil ? "Setup needed" : provider.status.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }

                if let primary = provider.primaryWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(primary.label)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Spacer()
                            Text("\(primary.consumedPct.formatted(.number.precision(.fractionLength(0...1))))% consumed")
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textSecondary)
                        }

                        HairlineProgressBar(progress: primary.remainingPct, color: swatch, height: 8)

                        TokenlyHeader {
                            Text(provider.status.rawValue)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(provider.status == .exhausted ? TokenlyPalette.red : provider.status == .nearLimit ? TokenlyPalette.amber : TokenlyPalette.green)
                        } actions: {
                            Text(primary.resetLabel)
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                    }

                    if !provider.otherWindows.isEmpty {
                        Divider().overlay(TokenlyPalette.divider)

                        VStack(alignment: .leading, spacing: 12) {
                            Button {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) {
                                    if isExpanded { expandedIds.remove(provider.id) }
                                    else { expandedIds.insert(provider.id) }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text("Other quota windows (\(provider.otherWindows.count))")
                                        .font(.system(size: 12.5, weight: .medium))
                                }
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

                            if isExpanded {
                                ForEach(provider.otherWindows) { win in
                                    let liveReset = win.countdownSeconds.map {
                                        "Resets in \(TokenlyFormat.countdown($0))"
                                    } ?? win.resetLabel

                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(win.label)
                                                .font(.system(size: 12))
                                                .foregroundStyle(TokenlyPalette.textSecondary)
                                            Spacer(minLength: 8)
                                            let remaining = win.remainingPct.formatted(.number.precision(.fractionLength(0...1))) + "% left"
                                            ViewThatFits(in: .horizontal) {
                                                Text(remaining + " · " + liveReset).fixedSize()
                                                VStack(alignment: .trailing, spacing: 3) {
                                                    Text(remaining)
                                                    Text(liveReset).foregroundStyle(TokenlyPalette.textMuted)
                                                }
                                            }
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .monospacedDigit()
                                            .multilineTextAlignment(.trailing)
                                            .foregroundStyle(TokenlyPalette.textPrimary)
                                        }
                                        HairlineProgressBar(progress: win.remainingPct, color: swatch.opacity(0.78), height: 5)
                                    }
                                }
                            }
                        }
                    }
                } else if let cmd = provider.setupCommand {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(cmd)
                            .fixedSize(horizontal: false, vertical: true)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(TokenlyPalette.surfaceMuted)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(TokenlyPalette.border, lineWidth: 1)
                            )

                        Button {
                            store.copyToPasteboard(cmd)
                            copiedId = provider.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                if copiedId == provider.id { copiedId = nil }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: copiedId == provider.id ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(copiedId == provider.id ? TokenlyPalette.green : TokenlyPalette.textPrimary)
                                Text(copiedId == provider.id ? "Copied setup command" : (provider.setupActionLabel ?? "Copy command"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(TokenlyPalette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider().overlay(TokenlyPalette.divider)

            HStack {
                Text(provider.lifetimeLabel)
                    .font(.system(size: 12, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(TokenlyPalette.textSecondary)

                Spacer()

                HStack(spacing: 12) {
                    if let note = provider.statusNote {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                    Button("View usage") {
                        store.viewAgentUsage(provider.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.green)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .tokenlySurface()
    }

    @ViewBuilder
    private var focusRadarSection: some View {
        if let monitor = store.quotaMonitor {
            let config = monitor.focusConfig
            let nudges = monitor.activeFocusNudges

            if !config.isEnabled {
                HStack(spacing: 12) {
                    Image(systemName: "flame")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Builder’s Focus Mode is off")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Get alerted before 5-hour sprints or weekly allowances expire unused.")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                    Spacer()
                    Button("Enable Focus Mode") {
                        monitor.updateFocusConfig { $0.isEnabled = true }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .tokenlyControlSurface()
                }
                .tokenlyCard(padding: 14)
            } else if nudges.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.green)
                    Text("Builder’s Focus Mode active · Watching 5-hour and weekly quotas for expiring capacity")
                        .font(.system(size: 12))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                    Spacer()
                    Button("Pause") {
                        monitor.updateFocusConfig { $0.isEnabled = false }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textMuted)
                }
                .tokenlyCard(padding: 12)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.amber)
                        Text("Builder’s Focus Radar")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("\(nudges.count) \(nudges.count == 1 ? "window" : "windows")")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(TokenlyPalette.amber)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(TokenlyPalette.amber.opacity(0.14), in: Capsule())
                        if config.isWithinQuietHours(at: .now) {
                            Text("Quiet hours")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textMuted)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(TokenlyPalette.segmentedBg, in: Capsule())
                        }
                        Spacer()
                        Button("Turn off") {
                            monitor.updateFocusConfig { $0.isEnabled = false }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textMuted)
                    }

                    VStack(spacing: 8) {
                        ForEach(Array(nudges.prefix(3))) { nudge in
                            let tint = TokenlyAgentId(rawValue: nudge.provider.rawValue)?.tint(for: colorScheme) ?? TokenlyPalette.amber
                            HStack(alignment: .top, spacing: 10) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(tint)
                                    .frame(width: 9, height: 9)
                                    .padding(.top, 4)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(nudge.provider.quotaName)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(TokenlyPalette.textPrimary)
                                        Text(nudge.kind.rawValue)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(TokenlyPalette.textSecondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(TokenlyPalette.segmentedBg, in: Capsule())
                                    }
                                    Text(nudge.headline)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                    Text(nudge.detail)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(TokenlyPalette.textMuted)
                                }

                                Spacer(minLength: 12)

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(Int(nudge.remainingPercent.rounded()))% left")
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(TokenlyPalette.amber)
                                    Text("Resets in \(formatResetCountdown(nudge.remainingSeconds))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(TokenlyPalette.textMuted)
                                }
                            }
                            .padding(10)
                            .background(TokenlyPalette.surfaceMuted, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                .tokenlyCard(padding: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(TokenlyPalette.amber.opacity(0.35), lineWidth: 1)
                        .allowsHitTesting(false)
                )
            }
        }
    }

    private func formatResetCountdown(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        let days = clamped / 86_400
        let hours = (clamped % 86_400) / 3_600
        let minutes = (clamped % 3_600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(max(1, minutes))m"
    }
}
