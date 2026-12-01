import SwiftUI

/// Transparent, vector-drawn brand logos for the four tracked AI coding agents.
struct ProviderBrandLogo: View {
    let provider: ProviderID
    var color: Color = .primary
    var size: CGFloat = 14

    var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let rect = CGRect(
                x: (canvasSize.width - s) / 2,
                y: (canvasSize.height - s) / 2,
                width: s,
                height: s
            )

            switch provider {
            case .geminiCLI:
                drawGeminiStar(in: rect, context: &context)
            case .claudeCode:
                drawClaudeStarburst(in: rect, context: &context)
            case .codex:
                drawCodexKnot(in: rect, context: &context)
            case .antigravity:
                drawAntigravityMark(in: rect, context: &context)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // Google Gemini 4-point concave sparkle
    private func drawGeminiStar(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let r = rect.width * 0.46

        var path = Path()
        path.move(to: CGPoint(x: cx, y: cy - r))
        path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + r * 0.14, y: cy - r * 0.14))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + r * 0.14, y: cy + r * 0.14))
        path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - r * 0.14, y: cy + r * 0.14))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - r * 0.14, y: cy - r * 0.14))
        path.closeSubpath()

        context.fill(path, with: .color(color))
    }

    // Anthropic Claude organic radiating starburst
    private func drawClaudeStarburst(in rect: CGRect, context: inout GraphicsContext) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let maxR = rect.width * 0.46
        let anglesAndScales: [(Double, CGFloat)] = [
            (-90, 0.96), (-54, 0.84), (-18, 0.98), (18, 0.82), (54, 0.95),
            (90, 0.88), (126, 0.96), (162, 0.82), (198, 0.97), (234, 0.85),
        ]

        var path = Path()
        for (deg, scale) in anglesAndScales {
            let rad = deg * .pi / 180
            let tip = CGPoint(
                x: center.x + CGFloat(Foundation.cos(rad)) * maxR * scale,
                y: center.y + CGFloat(Foundation.sin(rad)) * maxR * scale
            )
            path.move(to: center)
            path.addLine(to: tip)
        }

        let strokeWidth = max(1.3, rect.width * 0.115)
        context.stroke(
            path,
            with: .color(color),
            style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
        )
    }

    // OpenAI / Codex interlocking hexagonal rosette
    private func drawCodexKnot(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let s = rect.width
        let ringOffset = s * 0.155
        let loopW = s * 0.34
        let loopH = s * 0.22
        let strokeW = max(1.1, s * 0.088)

        for i in 0..<6 {
            let angle = Angle.degrees(Double(i) * 60.0)
            var loop = Path(
                roundedRect: CGRect(
                    x: -loopW / 2,
                    y: -ringOffset - loopH / 2,
                    width: loopW,
                    height: loopH
                ),
                cornerRadius: loopH / 2
            )
            let transform = CGAffineTransform(translationX: cx, y: cy)
                .rotated(by: CGFloat(angle.radians))
            loop = loop.applying(transform)
            context.stroke(loop, with: .color(color), lineWidth: strokeW)
        }
    }

    // Antigravity chevron + orbital arc
    private func drawAntigravityMark(in rect: CGRect, context: inout GraphicsContext) {
        let s = rect.width
        let x0 = rect.minX
        let y0 = rect.minY
        let strokeW = max(1.3, s * 0.115)

        var apex = Path()
        apex.move(to: CGPoint(x: x0 + s * 0.2, y: y0 + s * 0.82))
        apex.addLine(to: CGPoint(x: x0 + s * 0.5, y: y0 + s * 0.16))
        apex.addLine(to: CGPoint(x: x0 + s * 0.8, y: y0 + s * 0.82))

        var orbit = Path()
        orbit.move(to: CGPoint(x: x0 + s * 0.14, y: y0 + s * 0.62))
        orbit.addQuadCurve(
            to: CGPoint(x: x0 + s * 0.86, y: y0 + s * 0.5),
            control: CGPoint(x: x0 + s * 0.5, y: y0 + s * 0.78)
        )

        let style = StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)
        context.stroke(apex, with: .color(color), style: style)
        context.stroke(orbit, with: .color(color), style: StrokeStyle(lineWidth: strokeW * 0.9, lineCap: .round))
    }
}
