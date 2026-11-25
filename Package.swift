// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TokenlyData",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "TokenlyData",
            path: "Tokenly",
            exclude: ["App", "Design", "MenuBar", "Overview", "WidgetShared", "Widgets", "Info.plist", "Tokenly.entitlements"],
            sources: ["Domain", "Persistence", "Providers"]
        ),
        .testTarget(name: "TokenlyDataTests", dependencies: ["TokenlyData"])
    ],
    swiftLanguageModes: [.v5]
)
