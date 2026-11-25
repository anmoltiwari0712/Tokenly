# Development handoff

- **Current milestone** Milestone 7 implementation and fixture verification are complete. The live Claude Code transcript check is pending.
- **Last completed implementation** Milestone 7 — Second Provider, Claude Code.
- **Implemented** An incremental, read-only importer for finalized Claude Code assistant usage, shared JSONL checkpointing, and independently selectable Codex, Claude Code, and Demo views. Repeated message blocks are deduplicated and missing cache counts remain explicit.
- **Recently modified** `Tokenly/Providers`, `Tokenly/Overview/RecordedOverview.swift`, the Overview controls, the Xcode target, and provider and repository tests.
- **Build and test status** The Command Line Tools build and all 15 tests passed. A macOS app check imported synthetic Codex and Claude Code transcripts into an isolated database, showed separate totals, and reopened with saved usage. Light and dark appearance and compact controls were inspected.
- **Outstanding verification** Claude Code `2.1.143` is installed on this Mac. The supported projects directory contains no saved transcripts, so validation against real Claude Code history is pending. Full Xcode remains unavailable. The Milestone 3 status-item and Milestone 4 signed widget gallery checks remain open.
- **Most recent relevant commit** `Add Claude Code usage import`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 8 when assigned

1. Read the Live Quota Monitoring milestone in [TASKS.md](TASKS.md), the quota requirements in [PRODUCT.md](PRODUCT.md), and the menu bar and widget snapshot contracts in [ARCHITECTURE.md](ARCHITECTURE.md).
2. Identify a supported source for a real provider’s remaining usage and reset times. Verify documented semantics, availability, and freshness before presenting values.
3. Connect validated quota snapshots to the menu bar and widgets. Keep unknown and stale states explicit and exercise notification and reset behavior using fixtures.
4. Build, verify, update the roadmap and handoff, commit, and push to private `origin`.
