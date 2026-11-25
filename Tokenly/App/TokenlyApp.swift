import SwiftUI

@main
struct TokenlyApp: App {
    var body: some Scene {
        Window("Tokenly", id: "main") {
            MainWindowView()
                .frame(minWidth: 640, minHeight: 480)
        }
        .defaultSize(width: 1000, height: 700)
        .windowResizability(.contentMinSize)
    }
}
