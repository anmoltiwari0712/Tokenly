import SwiftUI

/// Crisp vector brand emblems tuned for small and medium macOS surfaces (14-24pt).
struct ProviderBrandLogo: View {
    let provider: ProviderID
    var color: Color = .primary
    var size: CGFloat = 15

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
                drawAntigravityArch(in: rect, context: &context)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // Google Gemini 4-point concave star
    private func drawGeminiStar(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let r = rect.width * 0.46
        let pinch = r * 0.17

        var path = Path()
        path.move(to: CGPoint(x: cx, y: cy - r))
        path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + pinch, y: cy - pinch))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + pinch, y: cy + pinch))
        path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - pinch, y: cy + pinch))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - pinch, y: cy - pinch))
        path.closeSubpath()

        context.fill(path, with: .color(color))
    }

    // Anthropic Claude 8-ray starburst with crisp open gaps between rays
    private func drawClaudeStarburst(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let s = rect.width
        let startR = s * 0.135
        let endR = s * 0.46
        let strokeW = max(1.4, s * 0.105)

        // Core hub + 8 spaced rays that start slightly outside dead-center so gaps stay crisp
        let hub = Path(ellipseIn: CGRect(x: cx - s * 0.11, y: cy - s * 0.11, width: s * 0.22, height: s * 0.22))
        context.fill(hub, with: .color(color))

        var rays = Path()
        let offsets: [Double] = [0, 45, 90, 135, 180, 225, 270, 315]
        for (idx, deg) in offsets.enumerated() {
            let rad = (deg - 78.0) * .pi / 180.0
            let length = idx.isMultiple(of: 2) ? endR : (endR * 0.88)
            let p1 = CGPoint(
                x: cx + CGFloat(Foundation.cos(rad)) * startR,
                y: cy + CGFloat(Foundation.sin(rad)) * startR
            )
            let p2 = CGPoint(
                x: cx + CGFloat(Foundation.cos(rad)) * length,
                y: cy + CGFloat(Foundation.sin(rad)) * length
            )
            rays.move(to: p1)
            rays.addLine(to: p2)
        }
        context.stroke(rays, with: .color(color), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
    }

    // OpenAI / Codex 6-segment interlocking aperture around an open center hexagon
    private func drawCodexKnot(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let s = rect.width
        let innerR = s * 0.165
        let outerR = s * 0.435
        let strokeW = max(1.3, s * 0.105)

        var path = Path()
        for i in 0..<6 {
            let a0 = (Double(i) * 60.0 - 90.0) * .pi / 180.0
            let aMid = (Double(i) * 60.0 - 50.0) * .pi / 180.0
            let aNext = (Double(i + 1) * 60.0 - 65.0) * .pi / 180.0

            let innerStart = CGPoint(
                x: cx + CGFloat(Foundation.cos(a0)) * innerR,
                y: cy + CGFloat(Foundation.sin(a0)) * innerR
            )
            let petalPeak = CGPoint(
                x: cx + CGFloat(Foundation.cos(aMid)) * outerR,
                y: cy + CGFloat(Foundation.sin(aMid)) * outerR
            )
            let petalEnd = CGPoint(
                x: cx + CGFloat(Foundation.cos(aNext)) * (outerR * 0.78),
                y: cy + CGFloat(Foundation.sin(aNext)) * (outerR * 0.78)
            )
            let control = CGPoint(
                x: cx + CGFloat(Foundation.cos(aMid - 0.12)) * (outerR * 1.12),
                y: cy + CGFloat(Foundation.sin(aMid - 0.12)) * (outerR * 1.12)
            )

            path.move(to: innerStart)
            path.addQuadCurve(to: petalPeak, control: control)
            path.addLine(to: petalEnd)
        }

        context.stroke(
            path,
            with: .color(color),
            style: StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)
        )
    }

    // Antigravity smooth arched chevron
    private func drawAntigravityArch(in rect: CGRect, context: inout GraphicsContext) {
        let s = rect.width
        let x0 = rect.minX
        let y0 = rect.minY

        var outer = Path()
        outer.move(to: CGPoint(x: x0 + s * 0.17, y: y0 + s * 0.84))
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.50, y: y0 + s * 0.15),
            control1: CGPoint(x: x0 + s * 0.25, y: y0 + s * 0.52),
            control2: CGPoint(x: x0 + s * 0.38, y: y0 + s * 0.15)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.83, y: y0 + s * 0.84),
            control1: CGPoint(x: x0 + s * 0.62, y: y0 + s * 0.15),
            control2: CGPoint(x: x0 + s * 0.75, y: y0 + s * 0.52)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.66, y: y0 + s * 0.82),
            control1: CGPoint(x: x0 + s * 0.78, y: y0 + s * 0.88),
            control2: CGPoint(x: x0 + s * 0.70, y: y0 + s * 0.88)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.50, y: y0 + s * 0.53),
            control1: CGPoint(x: x0 + s * 0.59, y: y0 + s * 0.65),
            control2: CGPoint(x: x0 + s * 0.55, y: y0 + s * 0.53)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.34, y: y0 + s * 0.82),
            control1: CGPoint(x: x0 + s * 0.45, y: y0 + s * 0.53),
            control2: CGPoint(x: x0 + s * 0.41, y: y0 + s * 0.65)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.17, y: y0 + s * 0.84),
            control1: CGPoint(x: x0 + s * 0.30, y: y0 + s * 0.88),
            control2: CGPoint(x: x0 + s * 0.22, y: y0 + s * 0.88)
        )
        outer.closeSubpath()

        context.fill(outer, with: .color(color))
    }
}
