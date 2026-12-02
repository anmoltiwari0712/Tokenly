import SwiftUI
import AppKit

// MARK: - Hex Color Support

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        })
    }
}

struct TokenlyPalette {
    let colorScheme: ColorScheme
    var referenceDashboard = false

    // MARK: - Static adaptive palette aligned to calm macOS obsidian & alabaster
    static let canvas = Color.adaptive(light: 0xF8F9FB, dark: 0x0B0C0E)
    static let sidebar = Color.adaptive(light: 0xF1F3F6, dark: 0x0E1013)
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x121418)
    static let surfaceMuted = Color.adaptive(light: 0xF4F6F9, dark: 0x171A20)
    static let segmentedBg = Color.adaptive(light: 0xECEEF2, dark: 0x16191F)
    static let segmentedActive = Color.adaptive(light: 0xFFFFFF, dark: 0x222630)
    static let track = Color.adaptive(light: 0xECEEF2, dark: 0x1E222B)
    static let border = Color.adaptive(light: 0xE3E6EC, dark: 0x1E2128)
    static let divider = Color.adaptive(light: 0xEBEEF3, dark: 0x1A1D23)
    static let controlBorder = Color.adaptive(light: 0xDCE0E8, dark: 0x242832)

    static let textPrimary = Color.adaptive(light: 0x111418, dark: 0xF1F3F6)
    static let textSecondary = Color.adaptive(light: 0x5F6673, dark: 0x8E96A4)
    static let textMuted = Color.adaptive(light: 0x6E7582, dark: 0x848C9B)

    static let green = Color.adaptive(light: 0x16A34A, dark: 0x86EFAC)
    static let greenText = Color.adaptive(light: 0x15803D, dark: 0x86EFAC)
    static let indigo = Color.adaptive(light: 0x6366F1, dark: 0xA78BFA)
    static let amber = Color.adaptive(light: 0xD97706, dark: 0xFBBF24)
    static let blue = Color.adaptive(light: 0x2563EB, dark: 0x60A5FA)
    static let red = Color.adaptive(light: 0xDC2626, dark: 0xF87171)

    private func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        let rgb = colorScheme == .dark ? dark : light
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    var background: Color { referenceDashboard ? adaptive(0x0D0F12, 0xF5F6F8) : adaptive(0x101112, 0xF4F4F0) }
    var secondarySurface: Color { referenceDashboard ? adaptive(0x14171D, 0xFFFFFF) : adaptive(0x181A1B, 0xFEFEFC) }
    var elevatedSurface: Color { referenceDashboard ? adaptive(0x242A36, 0xECEEF2) : adaptive(0x202322, 0xEDEFEA) }
    var border: Color { referenceDashboard ? adaptive(0x222731, 0xE2E5EB) : adaptive(0x292D2C, 0xD9DDD6) }
    var primaryText: Color { referenceDashboard ? adaptive(0xF1F3F6, 0x111418) : adaptive(0xF2F3F2, 0x202521) }
    var mutedText: Color { referenceDashboard ? adaptive(0x9AA2B1, 0x5F6673) : adaptive(0x909590, 0x586159) }
    var accent: Color { referenceDashboard ? adaptive(0x86EFAC, 0x16A34A) : adaptive(0xB7F58B, 0x336443) }
    var warning: Color { referenceDashboard ? adaptive(0xFBBF24, 0xD97706) : adaptive(0xE9B66F, 0x865516) }
    var exhausted: Color { adaptive(0xF87171, 0xA43333) }

    func color(for status: QuotaStatus) -> Color {
        switch status {
        case .healthy: accent
        case .nearLimit: warning
        case .exhausted: exhausted
        case .unavailable, .awaitingRefresh, .stale: mutedText
        }
    }

    func tint(for provider: ProviderID) -> Color {
        switch provider {
        case .codex: adaptive(0x19C37D, 0x10A37F)
        case .claudeCode: adaptive(0xE88565, 0xD97757)
        case .antigravity: adaptive(0xA78BFA, 0x7C3AED)
        case .geminiCLI: adaptive(0x3B82F6, 0x1D4ED8)
        }
    }
}
