import SwiftUI

private struct ReferenceDashboardKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var referenceDashboard: Bool {
        get { self[ReferenceDashboardKey.self] }
        set { self[ReferenceDashboardKey.self] = newValue }
    }
}

struct DashboardHeading: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        let palette = TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard)
        VStack(alignment: .leading, spacing: referenceDashboard ? 3 : 4) {
            Text(title).font(.system(size: referenceDashboard ? 22 : 29, weight: .semibold))
                .tracking(referenceDashboard ? -0.5 : -1.2)
                .foregroundStyle(palette.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(referenceDashboard ? .system(size: 13) : .callout)
                .foregroundStyle(palette.mutedText)
        }
    }
}

private struct DashboardSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    func body(content: Content) -> some View {
        let palette = TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .background(palette.secondarySurface, in: shape)
            .overlay { shape.strokeBorder(palette.border).allowsHitTesting(false) }

    }
}

extension View {
    func dashboardSurface() -> some View { modifier(DashboardSurface()) }
}

struct AgentGlyph: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    let provider: ProviderID

    var body: some View {
        let color = TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard).tint(for: provider)
        Image(systemName: provider.quotaSymbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 32, height: 32)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Text(title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(color)
                    .frame(width: 23, height: 23).background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
            }
            Text(value).font(.system(size: 27, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15).dashboardSurface()
        .accessibilityElement(children: .combine)
    }
}

enum DashboardNumberFormat: String, CaseIterable {
    case international = "International"
    case indian = "Indian"

    private var locale: Locale { Locale(identifier: self == .international ? "en_US" : "en_IN") }

    func compact(_ value: Int64) -> String {
        value.formatted(.number.locale(locale).notation(.compactName).precision(.fractionLength(0...2)))
    }

    func compactQuantity(_ value: Double) -> String {
        value.formatted(.number.locale(locale).notation(.compactName).precision(.fractionLength(0...2)))
    }

    func exact(_ value: Int64) -> String { value.formatted(.number.locale(locale)) }
}

/// The native menu retains type-ahead, checkmarks and keyboard navigation.
struct DashboardMenu<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    let title: String
    let value: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let palette = TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard)
        Menu(content: content) {
            Label(value, systemImage: symbol)
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible)
        .font(.system(size: referenceDashboard ? 12 : 13, weight: .medium)).tint(palette.primaryText)
        .fixedSize().padding(.horizontal, 10).padding(.vertical, 5)
        .background(referenceDashboard ? (scheme == .dark ? Color(red: 0x16/255.0, green: 0x19/255.0, blue: 0x20/255.0) : .white) : palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.border, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityLabel(title).accessibilityValue(value).help(title)
    }
}

struct DashboardPeriodControl: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    @Binding var selection: OverviewRange

    var body: some View {
        let palette = TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard)
        HStack(spacing: 2) {
            ForEach(OverviewRange.allCases) { range in
                let active = range == selection
                Button {
                    selection = range
                } label: {
                    Text(range.rawValue)
                        .font(.system(size: referenceDashboard ? 12 : 13, weight: active ? .medium : .regular))
                        .padding(.horizontal, referenceDashboard ? 10 : 8).padding(.vertical, 4)
                        .foregroundStyle(active ? (referenceDashboard ? palette.primaryText : palette.accent) : palette.mutedText)
                        .background(active ? (referenceDashboard ? (scheme == .dark ? Color(red: 0x24/255.0, green: 0x2A/255.0, blue: 0x36/255.0) : .white) : palette.accent.opacity(0.12)) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .shadow(color: active && referenceDashboard && scheme == .light ? .black.opacity(0.04) : .clear, radius: 1, x: 0, y: 1)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help("Show usage for " + range.rawValue.lowercased())
            }
        }.fixedSize().padding(2)
        .background(referenceDashboard ? (scheme == .dark ? Color(red: 0x17/255.0, green: 0x1B/255.0, blue: 0x22/255.0) : Color(red: 0xEC/255.0, green: 0xEE/255.0, blue: 0xF2/255.0)) : palette.secondarySurface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.border, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityElement(children: .contain).accessibilityLabel("Date range")
    }
}

struct AgentFilterMenu: View {
    @Binding var provider: ProviderID?
    var title = "Filter by agent"
    var all = "All agents"

    var body: some View {
        DashboardMenu(title: title, value: provider?.quotaName ?? all,
                      symbol: provider?.quotaSymbol ?? "square.stack.3d.up") {
            Picker(title, selection: $provider) {
                Text(all).tag(nil as ProviderID?)
                ForEach(ProviderID.allCases, id: \.self) { agent in
                    Label(agent.quotaName, systemImage: agent.quotaSymbol).tag(Optional(agent))
                }
            }.pickerStyle(.inline)
        }
    }
}

struct ShareMeter: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    let fraction: Double
    let tint: Color
    var height: CGFloat = 8

    var body: some View {
        let trackColor = referenceDashboard ? (scheme == .dark ? Color(red: 0x22/255.0, green: 0x27/255.0, blue: 0x32/255.0) : Color(red: 0xEC/255.0, green: 0xEE/255.0, blue: 0xF2/255.0)) : Color.secondary.opacity(0.15)
        Capsule().fill(trackColor)
            .overlay(alignment: .leading) {
                Capsule().fill(tint).tokenlyBarFill(fraction)
            }
            .clipShape(Capsule())
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

struct DashboardSwatch: View {
    let color: Color
    var size: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: 2.5)
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct DashboardSearch: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.referenceDashboard) private var referenceDashboard
    let placeholder: String
    @Binding var text: String

    var body: some View {
        let palette = TokenlyPalette(colorScheme: scheme, referenceDashboard: referenceDashboard)
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Color(red: 0x7D/255.0, green: 0x85/255.0, blue: 0x94/255.0))
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .foregroundStyle(Color(red: 0x7D/255.0, green: 0x85/255.0, blue: 0x94/255.0))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(referenceDashboard ? (scheme == .dark ? Color(red: 0x14/255.0, green: 0x17/255.0, blue: 0x1D/255.0) : .white) : palette.secondarySurface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(referenceDashboard ? (scheme == .dark ? Color(red: 0x26/255.0, green: 0x2B/255.0, blue: 0x36/255.0) : Color(red: 0xDC/255.0, green: 0xE0/255.0, blue: 0xE8/255.0)) : palette.border, lineWidth: 1).allowsHitTesting(false) }
    }
}
