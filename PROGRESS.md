# Development handoff

- **Current milestone** Milestone 11 — Project Analytics. Implementation and local verification are complete. Signed WidgetKit delivery remains pending.
- **Implemented** Projects opens on a recent-first list with all-time input and output totals and providers. Each project opens its own analytics, with date filters, provider and model splits, a heatmap, and sessions. Filesystem paths stay out of the Projects interface. Local Antigravity conversation metadata attributes previously imported tokens by UUID and adds verified workspaces from older sessions with unavailable counts.
- **Widget** Project Tracker uses the same seven-day aggregation as Projects. It shares aggregate usage and project labels through the App Group and follows merge redirects. It opens the selected project from its widget link.
- **Verification** The Command Line Tools app built, the widget target sources typechecked, and all 32 tests passed. A local audit reconciled Projects plus Unassigned with the usage database for Today, 7 days, and All time. Native checks covered date filtering, the heatmap, light and dark appearance, and a narrow window. In an isolated database, the app preserved totals through a keyboard rename, merged project sessions, and updated both project and Unassigned totals after a session correction.
- **Projects follow-up verification** The standalone build and all 33 tests passed. The native app opened CrossFade and bilkuanmol.live from the directory into distinct detail reports. A local audit matched every request ID and both token totals for those projects to the Antigravity logs.
- **Outstanding verification** Signed app and widget delivery, Notification Center delivery, and the menu bar item with the main window closed. Claude Code is signed out and has no saved local transcripts. Antigravity sessions without a verified workspace remain Unassigned, and older transcripts with no metering expose unavailable counts. Gemini CLI history supports the verified main-session JSONL format.
- **Most recent relevant commit** `Show the project directory and recover Antigravity attribution`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 12 when assigned

Read Costs and Subscriptions in [TASKS.md](TASKS.md) and the accounting contracts in [ARCHITECTURE.md](ARCHITECTURE.md). Keep estimated API-equivalent value, observed API spending, and subscription cost distinct.
