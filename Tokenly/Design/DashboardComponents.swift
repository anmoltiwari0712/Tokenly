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
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .background(TokenlyPalette(colorScheme: scheme).secondarySurface, in: shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.085)).allowsHitTesting(false) }
            .shadow(color: .black.opacity(scheme == .dark ? 0.09 : 0.035), radius: 3, y: 2)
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
