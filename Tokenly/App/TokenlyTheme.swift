import SwiftUI
import AppKit

// MARK: - Reusable Components

struct TokenlyCardModifier: ViewModifier {
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(TokenlyPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(TokenlyPalette.border, lineWidth: 1)
            )
    }
}

extension View {
    func tokenlyCard(padding: CGFloat = 20) -> some View {
        modifier(TokenlyCardModifier(padding: padding))
    }

    func tokenlySurface() -> some View {
        self
            .background(TokenlyPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(TokenlyPalette.border, lineWidth: 1)
            )
    }
}

struct TokenlyLogoMark: View {
    var body: some View {
        HStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 2) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(TokenlyPalette.green)
                    .frame(width: 2.5, height: 5)
                RoundedRectangle(cornerRadius: 1)
                    .fill(TokenlyPalette.green)
                    .frame(width: 2.5, height: 8)
                RoundedRectangle(cornerRadius: 1)
                    .fill(TokenlyPalette.green)
                    .frame(width: 2.5, height: 11)
            }
            .frame(width: 20, height: 20)
            .background(TokenlyPalette.green.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            Text("tokenly.")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .tracking(-0.3)
                .foregroundStyle(TokenlyPalette.textPrimary)
        }
    }
}

struct NetworkIcon: View {
    var tint: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let s = min(w, h)
            let u = s / 24.0

            let topRect = CGRect(x: 9 * u, y: 2 * u, width: 6 * u, height: 6 * u)
            let leftRect = CGRect(x: 2 * u, y: 16 * u, width: 6 * u, height: 6 * u)
            let rightRect = CGRect(x: 16 * u, y: 16 * u, width: 6 * u, height: 6 * u)

            var path = Path()
            path.move(to: CGPoint(x: 12 * u, y: 8 * u))
            path.addLine(to: CGPoint(x: 12 * u, y: 12 * u))
            path.move(to: CGPoint(x: 5 * u, y: 16 * u))
            path.addLine(to: CGPoint(x: 5 * u, y: 13 * u))
            path.addQuadCurve(to: CGPoint(x: 6 * u, y: 12 * u), control: CGPoint(x: 5 * u, y: 12 * u))
            path.addLine(to: CGPoint(x: 18 * u, y: 12 * u))
            path.addQuadCurve(to: CGPoint(x: 19 * u, y: 13 * u), control: CGPoint(x: 19 * u, y: 12 * u))
            path.addLine(to: CGPoint(x: 19 * u, y: 16 * u))

            let strokeStyle = StrokeStyle(lineWidth: 1.6 * u, lineCap: .round, lineJoin: .round)
            context.stroke(path, with: .color(tint), style: strokeStyle)
            context.stroke(Path(roundedRect: topRect, cornerRadius: 1.2 * u), with: .color(tint), style: strokeStyle)
            context.stroke(Path(roundedRect: leftRect, cornerRadius: 1.2 * u), with: .color(tint), style: strokeStyle)
            context.stroke(Path(roundedRect: rightRect, cornerRadius: 1.2 * u), with: .color(tint), style: strokeStyle)
        }
        .frame(width: 15, height: 15)
    }
}

struct HairlineProgressBar: View {
    let progress: Double // 0...100
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(TokenlyPalette.track)
                Capsule()
                    .fill(color)
                    .frame(width: max(4, geo.size.width * CGFloat(min(max(progress, 0), 100) / 100.0)))
            }
        }
        .frame(height: height)
    }
}

struct AgentSwatchLabel: View {
    @Environment(\.colorScheme) private var colorScheme
    let agentId: TokenlyAgentId
    var fontSize: CGFloat = 12.5

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(agentId.tint(for: colorScheme))
                .frame(width: 8, height: 8)
            Text(agentId.displayName)
                .font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(TokenlyPalette.textSecondary)
        }
    }
}

struct RangeSegmentedPicker: View {
    @Binding var selection: TokenlyRange

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TokenlyRange.allCases) { range in
                Button {
                    selection = range
                } label: {
                    Text(range.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selection == range ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            selection == range
                                ? TokenlyPalette.segmentedActive
                                : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: 28)
        .background(TokenlyPalette.segmentedBg)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
        )
    }
}

// MARK: - Custom Dropdown / Menu Pickers

struct TokenlyMenuPicker<Content: View>: View {
    let title: String
    let selectedLabel: String
    var leadingIcon: String? = nil
    var width: CGFloat? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 6) {
            if let leadingIcon {
                Image(systemName: leadingIcon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            Text(selectedLabel)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(TokenlyPalette.textPrimary)

            if width != nil {
                Spacer(minLength: 2)
            }

            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(TokenlyPalette.textMuted)
        }
        .padding(.horizontal, 9)
        .frame(width: width)
        .frame(height: 28)
        .background(TokenlyPalette.segmentedBg)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
        )
        .overlay {
            Menu {
                content()
            } label: {
                Color.white.opacity(0.0001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
    }
}

struct TokenlyAgentMenuPicker: View {
    @Binding var selection: TokenlyAgentId?
    var width: CGFloat? = nil

    var body: some View {
        TokenlyMenuPicker(
            title: "Agent",
            selectedLabel: selection?.displayName ?? "All agents",
            leadingIcon: "square.stack.3d.up",
            width: width
        ) {
            Button("All agents") {
                selection = nil
            }
            Divider()
            ForEach(TokenlyAgentId.allCases) { agent in
                Button(agent.displayName) {
                    selection = agent
                }
            }
        }
    }
}

struct TokenlyMeasureMenuPicker: View {
    @Binding var selection: OverviewMeasure
    var width: CGFloat? = nil

    var body: some View {
        TokenlyMenuPicker(
            title: "Measure",
            selectedLabel: selection.label,
            leadingIcon: selection == .tokens ? "waveform.path.ecg" : (selection == .cost ? "dollarsign" : "bubble.left.and.bubble.right"),
            width: width
        ) {
            ForEach(OverviewMeasure.allCases) { m in
                Button(m.label) {
                    selection = m
                }
            }
        }
    }
}
