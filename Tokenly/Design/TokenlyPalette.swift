import SwiftUI

struct TokenlyPalette {
    let colorScheme: ColorScheme

    private func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        let rgb = colorScheme == .dark ? dark : light
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    var background: Color { adaptive(0x101112, 0xF4F4F0) }
    var secondarySurface: Color { adaptive(0x181A1B, 0xFEFEFC) }
    var elevatedSurface: Color { adaptive(0x202322, 0xEDEFEA) }
    var border: Color { adaptive(0x292D2C, 0xD9DDD6) }
    var primaryText: Color { adaptive(0xF2F3F2, 0x202521) }
    var mutedText: Color { adaptive(0x909590, 0x586159) }
    var accent: Color { adaptive(0xB7F58B, 0x336443) }
    var warning: Color { adaptive(0xE9B66F, 0x865516) }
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
        case .codex: accent
        case .claudeCode: adaptive(0xE9A273, 0xA2512A)
        case .antigravity: adaptive(0xAD9CFA, 0x68509F)
        case .geminiCLI: adaptive(0x81C9FF, 0x276C94)
        }
    }
}
