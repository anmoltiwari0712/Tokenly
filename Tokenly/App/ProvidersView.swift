import SwiftUI

struct ProvidersView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    @State private var localAgentFilter: TokenlyAgentId? = nil
    @State private var expandedIds: Set<TokenlyAgentId> = []
    @State private var copiedId: TokenlyAgentId? = nil
    @State private var isRefreshing = false

    private var visibleProviders: [ProviderStatus] {
        guard let filter = localAgentFilter else { return store.providers }
        return store.providers.filter { $0.id == filter }
    }

    private var visibleResets: [UpcomingResetItem] {
        guard let filter = localAgentFilter else { return store.upcomingResets }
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
                    TokenlyAgentMenuPicker(selection: $localAgentFilter)

                    Button {
                        isRefreshing = true
                        store.refreshQuotas()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            isRefreshing = false
                        }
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
                            TokenlyFormat.countdown($0 - store.countdownOffsetSec)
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
                            RoundedRectangle(cornerRadius: 3)
                                .fill(swatch)
                                .frame(width: 12, height: 12)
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
                        Text(provider.status == .unconfigured ? "Setup needed" : "CLI check")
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
                            Text(provider.status == .warning ? "Near limit" : "Healthy")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(provider.status == .warning ? TokenlyPalette.amber : TokenlyPalette.green)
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
                                        "Resets in \(TokenlyFormat.countdown($0 - store.countdownOffsetSec))"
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
                Text(provider.lifetimeTokensM > 0
                     ? "\(TokenlyFormat.volume(provider.lifetimeTokensM)) lifetime tokens"
                     : "No recorded usage")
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
}
