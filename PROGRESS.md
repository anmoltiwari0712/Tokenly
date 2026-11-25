# Development handoff

- **Current milestone** Milestone 2 is complete. Await an explicit assignment for Milestone 3.
- **Last completed milestone** Milestone 2 — Overview Dashboard.
- **Implemented** Labeled local demo data, an interactive Swift Charts usage chart, Today, 7 days, 30 days, and All time filters, token totals, activity metrics, and separate sample API spending, estimates, and credits. The existing sidebar routes to Overview and preserves the selected range across navigation.
- **Recently modified** `Tokenly/Overview`, `Tokenly/App/MainWindowView.swift`, `Tokenly.xcodeproj`, `scripts/build-local.sh`, `ARCHITECTURE.md`, `TASKS.md`, and `README.md`.
- **Build and test status** The Command Line Tools build passed with Swift 6.1.2 and the macOS 15.5 SDK, targeting macOS 14.0. A local fixture check verified all four bucket totals across six dates and time zones, including daylight saving transitions. The app ran on macOS 26.3. Smoke checks covered all range filters, chart selection by click and arrow key, light and dark appearance, and compact resizing and scrolling. Light appearance used an isolated copy of the same app binary forced to Aqua.
- **Known bugs** The compact All time chart clipped the last date label during a smoke check. Axis alignment and padding were adjusted in the verified build.
- **Outstanding verification** The final axis adjustment passed the build. Its visual recheck was unavailable because computer control was denied. Full Xcode is unavailable on the development Mac. Runtime checks used macOS 26.3.
- **Most recent relevant commit** `Build the Tokenly overview dashboard`. Run `git log -1 --format='%h %s' -- PROGRESS.md` from the checkout to get the commit hash for this handoff.

## Start Milestone 3 when assigned

1. Read the Milestone 3 entry in [TASKS.md](TASKS.md), the Menu bar requirements in [PRODUCT.md](PRODUCT.md), and [AGENTS.md](AGENTS.md).
2. Add a `MenuBarExtra` scene in `Tokenly/App/TokenlyApp.swift`. Keep the standalone window scene and use its `main` ID to reopen it. Check the current scene setup before changing app lifecycle behavior.
3. Create isolated sample quota snapshots with provider, remaining percentage, window, reset, and freshness. Build the menu bar popover around exhausted and approaching-limit states, countdowns, and access to the dashboard. Live provider quotas arrive in Milestone 8.
4. Register added sources in the Xcode target and in `scripts/build-local.sh` if they live outside its source folders. Build using [README.md](README.md) and verify the menu bar works after closing the main window and can reopen it.
5. Update the roadmap and handoff, commit the scoped changes, push to private `origin`, and stop.
