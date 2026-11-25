# Development handoff

- **Current milestone** Milestone 11 — Project Analytics. Implementation and local verification are complete. Signed WidgetKit delivery remains pending.
- **Implemented** Projects groups verified workspace paths by local checkout. Users can add workspaces, rename projects, merge and restore projects, and correct individual sessions. Projects includes date filters, token and request totals, provider and model splits, a heatmap, usage by day, week, or month, and session details.
- **Widget** Project Tracker uses the same seven-day aggregation as Projects. It shares aggregate usage and project labels through the App Group and follows merge redirects. It opens the selected project from its widget link.
- **Verification** The Command Line Tools app built, the widget target sources typechecked, and all 32 tests passed. A local audit reconciled Projects plus Unassigned with the usage database for Today, 7 days, and All time. Native checks covered date filtering, the heatmap, light and dark appearance, and a narrow window. In an isolated database, the app preserved totals through a keyboard rename, merged project sessions, and updated both project and Unassigned totals after a session correction.
- **Outstanding verification** Signed app and widget delivery, Notification Center delivery, and the menu bar item with the main window closed. Claude Code is signed out and has no saved local transcripts. Antigravity historical usage lacks verified workspace attribution and separate cache-write and reasoning counts. Gemini CLI history supports the verified main-session JSONL format. The verified Gemini CLI headless output carries session statistics.
- **Most recent relevant commit** `Add project analytics and tracker widget`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 12 when assigned

Read Costs and Subscriptions in [TASKS.md](TASKS.md) and the accounting contracts in [ARCHITECTURE.md](ARCHITECTURE.md). Keep estimated API-equivalent value, observed API spending, and subscription cost distinct.
