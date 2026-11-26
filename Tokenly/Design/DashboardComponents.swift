import SwiftUI

struct DashboardHeading: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 29, weight: .semibold)).tracking(-1.2)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct DashboardSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let palette = TokenlyPalette(colorScheme: scheme)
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
    let provider: ProviderID

    var body: some View {
        let color = TokenlyPalette(colorScheme: scheme).tint(for: provider)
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
    let title: String
    let value: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let palette = TokenlyPalette(colorScheme: scheme)
        Menu(content: content) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(palette.mutedText)
                Text(value).fontWeight(.medium)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(palette.mutedText)
            }
            .font(.callout).padding(.horizontal, 10).padding(.vertical, 5)
            .foregroundStyle(palette.primaryText)
            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(palette.border) }
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(title).accessibilityValue(value).help(title)
    }
}

struct DashboardPeriodControl: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selection: OverviewRange

    var body: some View {
        let palette = TokenlyPalette(colorScheme: scheme)
        HStack(spacing: 2) {
            ForEach(OverviewRange.allCases) { range in
                let active = range == selection
                Button {
                    selection = range
                } label: {
                    Text(range.rawValue)
                        .font(.callout.weight(active ? .semibold : .regular))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(active ? palette.accent : palette.mutedText)
                        .background(active ? palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help("Show usage for " + range.rawValue.lowercased())
            }
        }.fixedSize().padding(2)
        .background(palette.secondarySurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(palette.border).allowsHitTesting(false) }
        .accessibilityElement(children: .contain).accessibilityLabel("Date range")
    }
}
