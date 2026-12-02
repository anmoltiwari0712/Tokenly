import SwiftUI
import AppKit

// MARK: - Reusable Components

struct TokenlyCardModifier: ViewModifier {
    var padding: CGFloat = 20
    var fillRow = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: fillRow ? .infinity : nil, maxHeight: fillRow ? .infinity : nil, alignment: .topLeading)
            .background(TokenlyPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(TokenlyPalette.border, lineWidth: 0.75)
            )
    }
}

extension View {
    func tokenlyCard(padding: CGFloat = 20, fillRow: Bool = false) -> some View {
        modifier(TokenlyCardModifier(padding: padding, fillRow: fillRow))
    }

    func tokenlySurface() -> some View {
        self
            .background(TokenlyPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(TokenlyPalette.border, lineWidth: 0.75)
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
        Capsule().fill(TokenlyPalette.track)
            .overlay(alignment: .leading) {
                Capsule().fill(color).tokenlyBarFill(progress / 100)
            }
            .clipShape(Capsule())
            .frame(height: height)
            .accessibilityHidden(true)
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
        TokenlySegmentedControl(options: TokenlyRange.allCases, selection: $selection, title: "Date range", label: \.label)
    }
}

struct TokenlySegmentedControl<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: String
    var height: CGFloat = 28
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selection == option ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
                        .padding(.horizontal, 9)
                        .frame(height: height - 4)
                        .background(
                            selection == option
                                ? TokenlyPalette.segmentedActive
                                : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .fixedSize(horizontal: true, vertical: false)
        .padding(2)
        .frame(height: height)
        .background(TokenlyPalette.segmentedBg)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }
}

// MARK: - Custom Dropdown / Menu Pickers

enum TokenlyMenuItem {
    case action(String, icon: String? = nil, checked: Bool = false, enabled: Bool = true, perform: () -> Void)
    case separator
    case submenu(String, [TokenlyMenuItem])
}

struct TokenlyMenuPicker: View {
    let title: String
    let selectedLabel: String
    var leadingIcon: String? = nil
    var width: CGFloat? = nil
    var height: CGFloat = 28
    let items: [TokenlyMenuItem]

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
            if width != nil { Spacer(minLength: 2) }
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(TokenlyPalette.textMuted)
        }
        .padding(.horizontal, 9)
        .frame(width: width, height: height)
        .fixedSize()
        .tokenlyControlSurface()
        .accessibilityHidden(true)
        .overlay {
            TokenlyPullDownButton(title: title, selection: selectedLabel == title ? nil : selectedLabel, items: items)
        }
    }
}

private struct TokenlyPullDownButton: NSViewRepresentable {
    let title: String
    let selection: String?
    let items: [TokenlyMenuItem]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        // The SwiftUI label supplies the appearance. The native button tracks its entire frame.
        button.isTransparent = true
        button.isBordered = false
        (button.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = context.coordinator
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        button.menu = menu
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.items = items
        button.isEnabled = context.environment.isEnabled
        button.setAccessibilityLabel(title)
        button.setAccessibilityValue(selection)
        button.toolTip = title
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    final class Coordinator: NSObject, NSMenuDelegate {
        var items: [TokenlyMenuItem] = []
        private var actions: [ObjectIdentifier: () -> Void] = [:]

        func menuNeedsUpdate(_ menu: NSMenu) {
            actions.removeAll(keepingCapacity: true)
            menu.removeAllItems()
            menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
            populate(menu, with: items)
        }

        private func populate(_ menu: NSMenu, with items: [TokenlyMenuItem]) {
            for item in items {
                switch item {
                case let .action(title, icon, checked, enabled, perform):
                    let row = NSMenuItem(title: title, action: #selector(selectItem(_:)), keyEquivalent: "")
                    row.target = self
                    row.state = checked ? .on : .off
                    row.isEnabled = enabled
                    if let icon { row.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
                    actions[ObjectIdentifier(row)] = perform
                    menu.addItem(row)
                case .separator:
                    menu.addItem(.separator())
                case let .submenu(title, children):
                    let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    let submenu = NSMenu(title: title)
                    submenu.autoenablesItems = false
                    populate(submenu, with: children)
                    row.submenu = submenu
                    menu.addItem(row)
                }
            }
        }

        @objc private func selectItem(_ item: NSMenuItem) { actions[ObjectIdentifier(item)]?() }
    }
}

extension View {
    func tokenlyControlSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return background(TokenlyPalette.segmentedBg, in: shape)
            .overlay { shape.strokeBorder(TokenlyPalette.controlBorder).allowsHitTesting(false) }
    }
}

struct TokenlyAgentMenuPicker: View {
    @Binding var selection: TokenlyAgentId?
    var width: CGFloat? = nil
    var height: CGFloat = 28

    var body: some View {
        TokenlyMenuPicker(
            title: "Agent",
            selectedLabel: selection?.displayName ?? "All agents",
            leadingIcon: "square.stack.3d.up",
            width: width,
            height: height,
            items: [
                .action("All agents", checked: selection == nil) { selection = nil },
                .separator
            ] + TokenlyAgentId.allCases.map { agent in
                .action(agent.displayName, checked: selection == agent) { selection = agent }
            }
        )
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
            width: width,
            items: OverviewMeasure.allCases.map { measure in
                .action(measure.label, checked: selection == measure) { selection = measure }
            }
        )
    }
}

// Equalizes cards within each row and moves whole cards to a new row as space runs out.
struct TokenlyCardGrid: Layout {
    var minimumColumnWidth: CGFloat
    var maximumColumns = 2
    var spacing: CGFloat = 20
    var firstColumnShare: CGFloat? = nil

    private struct Arrangement {
        let widths: [CGFloat]
        let rowHeights: [CGFloat]

        var columns: Int { widths.count }
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> Arrangement {
        var columns = min(maximumColumns, max(1, Int((width + spacing) / (minimumColumnWidth + spacing))))
        if maximumColumns == 4, columns == 3 { columns = 2 }
        let available = max(0, width - CGFloat(columns - 1) * spacing)
        var widths = Array(repeating: available / CGFloat(columns), count: columns)
        if columns == 2, let firstColumnShare {
            widths[0] = min(available - minimumColumnWidth, max(minimumColumnWidth, available * firstColumnShare))
            widths[1] = available - widths[0]
        }
        var heights: [CGFloat] = []
        for (index, view) in subviews.enumerated() {
            let measured = view.sizeThatFits(ProposedViewSize(width: widths[index % columns], height: nil)).height
            if index % columns == 0 {
                heights.append(measured)
            } else {
                heights[heights.count - 1] = max(heights[heights.count - 1], measured)
            }
        }
        return Arrangement(widths: widths, rowHeights: heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fallback = minimumColumnWidth * CGFloat(maximumColumns) + CGFloat(maximumColumns - 1) * spacing
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? fallback
        let layout = arrangement(width: width, subviews: subviews)
        let height = layout.rowHeights.reduce(0, +) + CGFloat(max(0, layout.rowHeights.count - 1)) * spacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrangement(width: bounds.width, subviews: subviews)
        var x = bounds.minX
        var y = bounds.minY
        for (index, view) in subviews.enumerated() {
            let column = index % layout.columns
            let height = layout.rowHeights[index / layout.columns]
            view.place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: layout.widths[column], height: height))
            x += layout.widths[column] + spacing
            if column == layout.columns - 1 {
                x = bounds.minX
                y += height + spacing
            }
        }
    }
}

struct TokenlyHeader<Heading: View, Actions: View>: View {
    @ViewBuilder let heading: () -> Heading
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) {
                heading().fixedSize()
                Spacer(minLength: 0)
                actions().fixedSize()
            }
            VStack(alignment: .leading, spacing: 12) {
                heading().frame(maxWidth: .infinity, alignment: .leading)
                actions()
            }
        }
    }
}

extension View {
    func tokenlyScrollableColumns(minWidth: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            frame(minWidth: minWidth)
            ScrollView(.horizontal) {
                frame(width: minWidth)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    func tokenlyMetricTransition(_ value: String) -> some View {
        modifier(TokenlyMetricTransition(value: value))
    }

    func tokenlyBarFill(_ fraction: Double, anchor: UnitPoint = .leading) -> some View {
        modifier(TokenlyBarFill(fraction: fraction, anchor: anchor))
    }
}

private struct TokenlyMetricTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: String

    func body(content: Content) -> some View {
        content.contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: value)
    }
}

private struct TokenlyBarFill: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    let fraction: Double
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        let fill = fraction.isFinite ? min(1, max(0, fraction)) : 0
        let scale = reduceMotion || appeared ? fill : 0
        content
            .scaleEffect(x: anchor == .bottom ? 1 : scale, y: anchor == .bottom ? scale : 1, anchor: anchor)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.42), value: scale)
            .onAppear { appeared = true }
    }
}

struct TokenlyCompositionBar: View {
    struct Segment {
        let amount: Double
        let color: Color
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let segments: [Segment]

    var body: some View {
        let total = segments.reduce(0) { $0 + max(0, $1.amount) }
        GeometryReader { geometry in
            Capsule().fill(TokenlyPalette.track)
                .overlay(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(segments.indices, id: \.self) { index in
                            let segment = segments[index]
                            Rectangle().fill(segment.color)
                                .frame(width: total > 0 ? geometry.size.width * (max(0, segment.amount) / total) : 0)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: segments.map(\.amount))
                    .tokenlyBarFill(total > 0 ? 1 : 0)
                }.clipShape(Capsule())
        }.frame(height: 10).accessibilityHidden(true)
    }
}
