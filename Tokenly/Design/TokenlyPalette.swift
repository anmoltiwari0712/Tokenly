import SwiftUI

struct TokenlyPalette {
    let colorScheme: ColorScheme

    var accent: Color {
        colorScheme == .dark
            ? Color(red: 183.0 / 255, green: 245.0 / 255, blue: 139.0 / 255)
            : Color(red: 55.0 / 255, green: 102.0 / 255, blue: 41.0 / 255)
    }

    var background: Color {
        colorScheme == .dark
            ? Color(red: 17.0 / 255, green: 17.0 / 255, blue: 19.0 / 255)
            : Color(nsColor: .windowBackgroundColor)
    }

    var secondarySurface: Color {
        colorScheme == .dark
            ? Color(red: 28.0 / 255, green: 28.0 / 255, blue: 30.0 / 255)
            : Color(nsColor: .controlBackgroundColor)
    }

    var mutedText: Color {
        colorScheme == .dark
            ? Color(red: 161.0 / 255, green: 161.0 / 255, blue: 170.0 / 255)
            : Color(nsColor: .secondaryLabelColor)
    }
}
