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
    @Environment(\.referenceDashboard) private var referenceDashboard
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: referenceDashboard ? 23 : 29, weight: .semibold))
                .tracking(referenceDashboard ? -0.5 : -1.2)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.callout).foregroundStyle(.secondary)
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
        .font(.callout.weight(.medium)).tint(palette.primaryText)
        .fixedSize().padding(.horizontal, 9).padding(.vertical, 4)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(palette.border).allowsHitTesting(false) }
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
                        .font(.callout.weight(active ? .semibold : .regular))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(active ? (referenceDashboard ? palette.primaryText : palette.accent) : palette.mutedText)
                        .background(active ? (referenceDashboard ? (scheme == .dark ? palette.elevatedSurface : .white) : palette.accent.opacity(0.12)) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help("Show usage for " + range.rawValue.lowercased())
            }
        }.fixedSize().padding(2)
        .background(referenceDashboard ? palette.background : palette.secondarySurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(palette.border).allowsHitTesting(false) }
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
    let fraction: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(.secondary.opacity(0.15))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: geometry.size.width * min(1, max(0, fraction)))
                }
        }.frame(height: height).accessibilityHidden(true)
    }
}

struct DashboardSwatch: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct DashboardSearch: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(placeholder, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 10).padding(.vertical, 7).dashboardSurface()
    }
}
