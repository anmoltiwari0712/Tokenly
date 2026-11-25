# Development handoff

- **Current milestone** Milestone 3 implementation is ready. The native status-item smoke check is pending.
- **Last fully verified milestone** Milestone 2 — Overview Dashboard.
- **Implemented** A native `MenuBarExtra` with labeled demo quotas, four provider states, reset countdowns, refresh, five saved indicator formats, and Dashboard, Providers, Settings, and Quit actions. The app stays running when its last window closes.
- **Recently modified** `Tokenly/MenuBar`, `Tokenly/App/TokenlyApp.swift`, `Tokenly/App/MainWindowView.swift`, `Tokenly.xcodeproj`, `scripts/build-local.sh`, and the project documentation.
- **Build and test status** The Command Line Tools build and signature verification passed. A deterministic quota check covered status classification, indicator formats, reset sorting, and rollover. On macOS 26.3, the release app stayed running after closing Overview. An isolated window using the production panel verified light and dark appearance, refresh, countdown display, indicator controls, Dashboard, Providers, Settings, and Quit.
- **Outstanding verification** Computer control could inspect app windows but couldn't reach the macOS status item. On the regular app build, close Overview, click the menu bar gauge, verify the popover and indicator changes, and use Dashboard to reopen Overview. Full Xcode remains unavailable on this Mac.
- **Most recent relevant commit** `Add the Tokenly menu bar companion`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 4 when assigned

1. Read the Milestone 4 entry in [TASKS.md](TASKS.md), the widget requirements in [PRODUCT.md](PRODUCT.md), and the snapshot plan in [ARCHITECTURE.md](ARCHITECTURE.md).
2. Check for full Xcode and the signing setup that can enable the same App Group on the app and the WidgetKit extension. Use a test build with matching entitlements for desktop widget gallery verification.
3. Add the WidgetKit target, sanitized shared snapshots, App Intents configuration, and small, medium, and large widgets. Reuse `Tokenly/MenuBar/QuotaSnapshot.swift` as the app-side quota source and keep fixture data local.
4. Add freshness and deep links to the standalone window. Verify widget insertion and links in the native widget gallery, update the roadmap and handoff, then commit and push to private `origin`.
