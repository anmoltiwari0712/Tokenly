# Tokenly

**Know what you burn.** Native macOS AI usage analytics for developers. See the [product specification](PRODUCT.md) and [roadmap](TASKS.md).

## Build and run

Tokenly targets macOS 14 Sonoma and later. With Xcode 15 or newer installed, open `Tokenly.xcodeproj`, choose the `Tokenly` scheme and **My Mac**, then press **⌘R**. To build and launch from a terminal, run the following from the repository root.

```sh
xcodebuild -project Tokenly.xcodeproj -scheme Tokenly -destination 'platform=macOS' -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Tokenly.app
```

For the foundation, Swift and the macOS SDK from Xcode Command Line Tools also suffice.

```sh
sh scripts/build-local.sh
open .build/local/Tokenly.app
```

To install the local build, drag `Tokenly.app` into Applications. It then opens as a standalone application. See [AGENTS.md](AGENTS.md) for development conventions and [PROGRESS.md](PROGRESS.md) for the latest verification.

## Provider support and privacy

Overview displays labeled demo usage, API spending, estimates, and credits. Click the gauge in the macOS menu bar for demo provider quotas, reset countdowns, and dashboard shortcuts. Use **Options → Indicator** to change what the gauge displays.

Provider collection is planned to start with Codex, Claude Code, Antigravity, and Gemini CLI. Tokenly's design keeps conversation content and source code out of collected records and requires no account or backend.

## Distribution

Local builds use an ad-hoc signature for development on the build Mac. For external distribution, the production milestone will document Developer ID signing, hardened runtime, notarization and stapling, release packaging, and the signing requirements for the widget extension and App Group. A public release is pending that work.
