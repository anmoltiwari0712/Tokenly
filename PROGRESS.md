# Development handoff

- **Current milestone** Milestone 8 implementation and live Codex verification are complete. Signed WidgetKit and Notification Center checks remain open.
- **Last completed implementation** Milestone 8 — Live Quota Monitoring.
- **Implemented** Read the canonical Codex allowance through the documented App Server. Providers, the menu bar, and widget snapshots share validated quota windows, remaining percentages, reset times, and observation freshness. Add opt-in alerts on low and exhausted allowance transitions.
- **Recently modified** `Tokenly/Providers/CodexQuotaClient.swift`, `Tokenly/Domain/QuotaSnapshot.swift`, `Tokenly/App/QuotaMonitor.swift`, the quota panel, and widget timelines.
- **Build and test status** The Command Line Tools build and all 20 tests passed. Widget sources type-checked for macOS 14. A live reference read matched Tokenly’s percentage, duration, and Unix reset timestamp. The Providers panel displayed the live weekly window in light and dark appearance and refreshed manually. A fixture checked two windows independently.
- **Outstanding verification** This Mac has Command Line Tools and no valid signing identity. Signed widget gallery and Notification Center delivery remain unverified. The menu bar item with the main window closed and real Claude Code usage import remain pending. The installed Claude Code CLI has no saved local transcripts.
- **Most recent relevant commit** `Import recorded usage automatically`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Overview follow-up

Codex and Claude Code history now import at launch and on a 30-second cycle while Tokenly runs. The Overview button was removed. Source and date range select displayed usage, and the selected provider’s disclosure shows the latest check and diagnostics. The macOS local build and all 20 tests passed. An isolated app verified launch and periodic imports from synthetic transcripts, duplicate suppression, and provider and date filtering.

## Start Milestone 9 when assigned

1. Read the Antigravity Integration milestone in [TASKS.md](TASKS.md) and the provider data contracts in [ARCHITECTURE.md](ARCHITECTURE.md).
2. Inspect permitted local Antigravity metadata. Verify token semantics, request identities, workspace attribution, and the data formats before importing records.
3. Build and verify the scoped adapter or document why reliable extraction is unavailable. Update the roadmap and handoff, commit, and push to private `origin`.
