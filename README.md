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
2. Build and launch the signed `Tokenly` scheme. The app embeds `TokenlyWidgets.appex` in `Contents/PlugIns` and publishes Codex quota snapshots after each successful refresh.
3. Control-click the desktop, choose **Edit Widgets**, and search for **Tokenly**. Add **Provider Quota**, **Provider Quotas**, or **Usage Overview**. Use **Edit Widget** to choose the providers shown in the small and medium widgets.
4. Check that the widgets agree with the most constrained Codex window in Providers. Click a quota widget to open Providers or the overview widget to open Overview.

## Provider support and privacy

Overview displays labeled demo usage, API spending, estimates, and credits. The **Providers** page and the menu bar gauge show live Codex account quota when an installed Codex CLI or ChatGPT-bundled CLI is signed in. Refresh runs at launch, every five minutes while Tokenly runs, and at a reported reset boundary when it falls between checks. A reading expires after 15 minutes. The menu bar and widgets use the window with the lowest reported remaining percentage. **Options → Indicator** changes the gauge, and **Options → Quota alerts** enables macOS alerts when observed remaining allowance crosses 20% or reaches zero. Other providers show their recorded usage on **Providers**, alongside a link to the provider’s own quota guide. **View usage** opens that provider’s all-time Overview. The **Refresh Codex quota** button updates Codex’s live allowance. [Codex App Server rate limits](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)

Tokenly checks local Codex, Claude Code, Antigravity, and Gemini CLI usage at launch and about every 30 seconds while the app is running. The **Usage source** and **Date range** filters update Overview immediately. The selected provider’s import details below the chart show the last check, new responses, duplicates, and skipped records.

- **Codex** reads OpenAI `token_usage_record` rollouts from the `0.171.0` line in `sessions` and `archived_sessions` under `~/.codex` or an absolute `CODEX_HOME` supplied to Tokenly.
- **Claude Code** reads main-session `projects/<project>/<session>.jsonl` transcripts under `~/.claude` or an absolute `CLAUDE_CONFIG_DIR` supplied to Tokenly. The importer accepts the finalized usage fields from the Claude Code `2.1` line starting at `2.1.97`. [Claude Code transcript locations](https://code.claude.com/docs/en/claude-directory), [Claude Code 2.1.97 changelog](https://code.claude.com/docs/en/changelog#2-1-97)

- **Antigravity** reads the App and IDE conversation transcripts with recorded token fields. Overview includes reported fresh input, cache reads, and output from completed model responses. Transcripts without token fields are flagged in import details. Separate reasoning, cache writes, and workspace attribution are unavailable. [Antigravity transcript locations](https://antigravity.google/docs/hooks)
- **Gemini CLI** reads supported main-session `session-*.jsonl` logs from the `gemini` tool. The importer validates cached input, tool prompt tokens, output, and reasoning against the recorded response total. It assigns a workspace when the project marker matches the session. [Gemini CLI session management](https://geminicli.com/docs/cli/session-management/)

Use **Usage source** to select **Codex**, **Claude Code**, **Antigravity**, **Gemini CLI**, or **Demo**. Recorded totals reflect the supported local responses imported for that provider. Costs and credits are unavailable for these sources. Tokenly stores imported usage metadata locally. Live quota uses the existing Codex sign-in through its App Server.

## Data engine tests

The test suite uses temporary SQLite files and synthetic usage and quota fixtures. With full Xcode selected, run `swift test --disable-swift-testing`. With Xcode Command Line Tools, run the same cases through Swift Testing.

```sh
xcrun swift test --disable-xctest --enable-swift-testing
```

## Distribution

The Command Line Tools build uses an ad-hoc signature for development on this Mac. For external distribution, the production milestone will document Developer ID signing, hardened runtime, notarization and stapling, release packaging, and App Group provisioning.
