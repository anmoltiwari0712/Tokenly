# Tokenly

**Know what you burn.** Native macOS AI usage analytics for developers. See the [product specification](PRODUCT.md) and [roadmap](TASKS.md).

## Build and run

Tokenly targets macOS 14 Sonoma and later. For the full app and widgets, use Xcode 16 or newer with the signing setup below. Open `Tokenly.xcodeproj`, choose the `Tokenly` scheme and **My Mac**, then press **⌘R**. With signing configured, the terminal build is also available.

```sh
xcodebuild -project Tokenly.xcodeproj -scheme Tokenly -destination 'platform=macOS' -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Tokenly.app
```

For standalone app development, the Command Line Tools build includes Overview and the menu bar companion.

```sh
sh scripts/build-local.sh
open .build/local/Tokenly.app
```

To install the local build, drag `Tokenly.app` into Applications. It then opens as a standalone application. See [AGENTS.md](AGENTS.md) for development conventions and [PROGRESS.md](PROGRESS.md) for the latest verification.

## Native widgets

1. Select the same Apple development team for `Tokenly` and `TokenlyWidgets` in Xcode. Register an App Group with that team and set the project’s `TOKENLY_APP_GROUP` to its identifier. The default is `group.com.tokenly.app`. Set `TOKENLY_BUNDLE_ID` if your team uses a different app bundle ID. Both targets use that base ID and the same App Group setting. [Apple App Group setup](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)
2. Build and launch the signed `Tokenly` scheme. The app embeds `TokenlyWidgets.appex` in `Contents/PlugIns` and publishes a demo usage snapshot at launch and when the menu bar refreshes.
3. Control-click the desktop, choose **Edit Widgets**, and search for **Tokenly**. Add **Provider Quota**, **Provider Quotas**, or **Usage Overview**. Use **Edit Widget** to choose the providers shown in the small and medium widgets.
4. Check that the widgets show the latest demo values after refreshing in the menu bar. Click a quota widget to open Providers or the overview widget to open Overview.

## Provider support and privacy

Overview displays labeled demo usage, API spending, estimates, and credits. Click the gauge in the macOS menu bar for demo provider quotas, reset countdowns, and dashboard shortcuts. Use **Options → Indicator** to change what the gauge displays.

Choose **Import Codex** in Overview to import local usage. Tokenly checks `sessions` and `archived_sessions` under `~/.codex` or an absolute `CODEX_HOME` supplied to its process. The importer supports OpenAI `token_usage_record` rollouts from the Codex `0.171.0` line. It validates response IDs and counters, skips unsupported formats, and reports new responses and skipped records in the import disclosure.

Use **Usage source** to switch between Codex and the demo. Codex totals reflect the supported local records imported so far. Costs and credits are unavailable in this source. Tokenly stores usage metadata locally and requires no account or backend.

## Data engine tests

The test suite uses temporary SQLite files and synthetic usage records. With full Xcode selected, run `swift test --disable-swift-testing`. With Xcode Command Line Tools, run the same cases through Swift Testing.

```sh
xcrun swift test --disable-xctest --enable-swift-testing
```

## Distribution

The Command Line Tools build uses an ad-hoc signature for development on this Mac. For external distribution, the production milestone will document Developer ID signing, hardened runtime, notarization and stapling, release packaging, and App Group provisioning.
