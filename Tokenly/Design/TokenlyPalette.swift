import SwiftUI

struct TokenlyPalette {
    let colorScheme: ColorScheme

    var accent: Color {
        colorScheme == .dark
            ? Color(red: 183.0 / 255, green: 245.0 / 255, blue: 139.0 / 255)
            : Color(red: 0.18, green: 0.40, blue: 0.29)
    }

    var background: Color {
        colorScheme == .dark
            ? Color(red: 17.0 / 255, green: 17.0 / 255, blue: 19.0 / 255)
            : Color(red: 0.955, green: 0.951, blue: 0.925)
    }

    var secondarySurface: Color {
        colorScheme == .dark
            ? Color(red: 0.117, green: 0.132, blue: 0.126)
            : Color(red: 1, green: 0.997, blue: 0.98)
    }

    var mutedText: Color {
        colorScheme == .dark
            ? Color(red: 161.0 / 255, green: 161.0 / 255, blue: 170.0 / 255)
            : Color(nsColor: .secondaryLabelColor)
    }
}

extension TokenlyPalette {
    func tint(for provider: ProviderID) -> Color {
        switch provider {
        case .codex: accent
        case .claudeCode: colorScheme == .dark ? Color(red: 0.99, green: 0.64, blue: 0.46) : Color(red: 0.65, green: 0.29, blue: 0.16)
        case .antigravity: colorScheme == .dark ? Color(red: 0.74, green: 0.69, blue: 1) : Color(red: 0.44, green: 0.34, blue: 0.72)
        case .geminiCLI: colorScheme == .dark ? Color(red: 0.51, green: 0.79, blue: 1) : Color(red: 0.15, green: 0.44, blue: 0.65)
        }
    }
}
