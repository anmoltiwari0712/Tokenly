import SwiftUI

/// Transparent, crisp vector brand logos tuned for small and medium macOS UI surfaces.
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
                drawCodexRosette(in: rect, context: &context)
            case .antigravity:
                drawAntigravityArch(in: rect, context: &context)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // Google Gemini crisp 4-point concave sparkle star
    private func drawGeminiStar(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let r = rect.width * 0.47
        let pinch = r * 0.14

        var path = Path()
        path.move(to: CGPoint(x: cx, y: cy - r))
        path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + pinch, y: cy - pinch))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + pinch, y: cy + pinch))
        path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - pinch, y: cy + pinch))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - pinch, y: cy - pinch))
        path.closeSubpath()

        context.fill(path, with: .color(color))
    }

    // Anthropic Claude sharp-valley radiating starburst (filled polygon so center stays clean)
    private func drawClaudeStarburst(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let s = rect.width
        let rayCount = 10
        let outerLengths: [CGFloat] = [0.47, 0.41, 0.48, 0.42, 0.47, 0.43, 0.48, 0.41, 0.47, 0.43]
        let innerR = s * 0.145
        let halfTipDeg = 5.5

        var path = Path()
        for i in 0..<rayCount {
            let baseDeg = Double(i) * (360.0 / Double(rayCount)) - 90.0
            let outerR = s * outerLengths[i % outerLengths.count]
            let stepHalf = 180.0 / Double(rayCount)

            let prevValleyRad = (baseDeg - stepHalf) * .pi / 180.0
            let tipLeftRad = (baseDeg - halfTipDeg) * .pi / 180.0
            let tipRightRad = (baseDeg + halfTipDeg) * .pi / 180.0
            let nextValleyRad = (baseDeg + stepHalf) * .pi / 180.0

            let valleyPt = CGPoint(
                x: cx + CGFloat(Foundation.cos(prevValleyRad)) * innerR,
                y: cy + CGFloat(Foundation.sin(prevValleyRad)) * innerR
            )
            let tipLeftPt = CGPoint(
                x: cx + CGFloat(Foundation.cos(tipLeftRad)) * outerR,
                y: cy + CGFloat(Foundation.sin(tipLeftRad)) * outerR
            )
            let tipRightPt = CGPoint(
                x: cx + CGFloat(Foundation.cos(tipRightRad)) * outerR,
                y: cy + CGFloat(Foundation.sin(tipRightRad)) * outerR
            )
            let nextValleyPt = CGPoint(
                x: cx + CGFloat(Foundation.cos(nextValleyRad)) * innerR,
                y: cy + CGFloat(Foundation.sin(nextValleyRad)) * innerR
            )

            if i == 0 {
                path.move(to: valleyPt)
            }
            path.addLine(to: tipLeftPt)
            path.addLine(to: tipRightPt)
            path.addLine(to: nextValleyPt)
        }
        path.closeSubpath()

        context.fill(path, with: .color(color))
    }

    // OpenAI / Codex hexagonal knot using clean destinationOut negative spaces
    private func drawCodexRosette(in rect: CGRect, context: inout GraphicsContext) {
        let cx = rect.midX
        let cy = rect.midY
        let s = rect.width

        context.drawLayer { layer in
            // 1. Six outer lobes forming the hexagonal flower
            let lobeDist = s * 0.21
            let lobeRadius = s * 0.21
            for i in 0..<6 {
                let angle = (Double(i) * 60.0 - 90.0) * .pi / 180.0
                let lx = cx + CGFloat(Foundation.cos(angle)) * lobeDist - lobeRadius
                let ly = cy + CGFloat(Foundation.sin(angle)) * lobeDist - lobeRadius
                let circle = Path(ellipseIn: CGRect(x: lx, y: ly, width: lobeRadius * 2, height: lobeRadius * 2))
                layer.fill(circle, with: .color(color))
            }

            // 2. Carve out crisp inner hexagon + 6 tangential spiral grooves
            layer.blendMode = .destinationOut

            var hex = Path()
            let hexR = s * 0.145
            for i in 0..<6 {
                let angle = (Double(i) * 60.0 - 90.0) * .pi / 180.0
                let pt = CGPoint(
                    x: cx + CGFloat(Foundation.cos(angle)) * hexR,
                    y: cy + CGFloat(Foundation.sin(angle)) * hexR
                )
                if i == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
            }
            hex.closeSubpath()
            layer.fill(hex, with: .color(.black))

            var cuts = Path()
            let cutStroke = max(1.15, s * 0.082)
            for i in 0..<6 {
                let vertexAngle = (Double(i) * 60.0 - 90.0) * .pi / 180.0
                let tangentAngle = vertexAngle + (.pi / 3.0)
                let start = CGPoint(
                    x: cx + CGFloat(Foundation.cos(vertexAngle)) * hexR,
                    y: cy + CGFloat(Foundation.sin(vertexAngle)) * hexR
                )
                let end = CGPoint(
                    x: start.x + CGFloat(Foundation.cos(tangentAngle)) * (s * 0.34),
                    y: start.y + CGFloat(Foundation.sin(tangentAngle)) * (s * 0.34)
                )
                cuts.move(to: start)
                cuts.addLine(to: end)
            }
            layer.stroke(cuts, with: .color(.black), style: StrokeStyle(lineWidth: cutStroke, lineCap: .round))
        }
    }

    // Antigravity smooth rounded chevron arch
    private func drawAntigravityArch(in rect: CGRect, context: inout GraphicsContext) {
        let s = rect.width
        let x0 = rect.minX
        let y0 = rect.minY

        var outer = Path()
        outer.move(to: CGPoint(x: x0 + s * 0.16, y: y0 + s * 0.84))
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.50, y: y0 + s * 0.14),
            control1: CGPoint(x: x0 + s * 0.24, y: y0 + s * 0.52),
            control2: CGPoint(x: x0 + s * 0.38, y: y0 + s * 0.14)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.84, y: y0 + s * 0.84),
            control1: CGPoint(x: x0 + s * 0.62, y: y0 + s * 0.14),
            control2: CGPoint(x: x0 + s * 0.76, y: y0 + s * 0.52)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.67, y: y0 + s * 0.82),
            control1: CGPoint(x: x0 + s * 0.79, y: y0 + s * 0.88),
            control2: CGPoint(x: x0 + s * 0.71, y: y0 + s * 0.88)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.50, y: y0 + s * 0.54),
            control1: CGPoint(x: x0 + s * 0.60, y: y0 + s * 0.66),
            control2: CGPoint(x: x0 + s * 0.56, y: y0 + s * 0.54)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.33, y: y0 + s * 0.82),
            control1: CGPoint(x: x0 + s * 0.44, y: y0 + s * 0.54),
            control2: CGPoint(x: x0 + s * 0.40, y: y0 + s * 0.66)
        )
        outer.addCurve(
            to: CGPoint(x: x0 + s * 0.16, y: y0 + s * 0.84),
            control1: CGPoint(x: x0 + s * 0.29, y: y0 + s * 0.88),
            control2: CGPoint(x: x0 + s * 0.21, y: y0 + s * 0.88)
        )
        outer.closeSubpath()

        context.fill(outer, with: .color(color))
    }
}
