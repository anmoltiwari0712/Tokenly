import SwiftUI

struct TokenlyPalette {
    let colorScheme: ColorScheme
    var referenceDashboard = false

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
    var accent: Color { referenceDashboard ? adaptive(0x86EFAC, 0x16713A) : adaptive(0xB7F58B, 0x336443) }
    var warning: Color { referenceDashboard ? adaptive(0xFBBF24, 0x895304) : adaptive(0xE9B66F, 0x865516) }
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
        case .claudeCode: referenceDashboard ? adaptive(0xFBBF24, 0x895304) : adaptive(0xE9A273, 0xA2512A)
        case .antigravity: referenceDashboard ? adaptive(0xA78BFA, 0x554BCE) : adaptive(0xAD9CFA, 0x68509F)
        case .geminiCLI: referenceDashboard ? adaptive(0x38BDF8, 0x036EAB) : adaptive(0x81C9FF, 0x276C94)
        }
    }
}
