# Development handoff

- **Current milestone** Milestone 6 is complete. Await an assignment for Milestone 7.
- **Last completed milestone** Milestone 6 — First Real Provider, Codex.
- **Implemented** A read-only incremental importer for validated per-response Codex `0.171.0` rollouts. It normalizes token buckets, attributes workspaces from explicit metadata, deduplicates by response ID, and reports progress and diagnostics. Overview shows persisted Codex history and offers a separate Demo source.
- **Recently modified** `Tokenly/Providers`, `Tokenly/Overview`, `Tokenly/App/MainWindowView.swift`, the Codex importer tests, package and app build wiring, and project documentation.
- **Build and test status** The Command Line Tools app build and 11 tests passed. A separate local check compared imported totals to every source response at the committed byte offsets. The macOS app imported real history, showed it in Overview, and picked up only newly appended responses on a second import.
- **Outstanding verification** The XCTest runner and signed Xcode builds require full Xcode. Milestone 3’s system status-item check and Milestone 4’s signed widget gallery checks remain open. Codex versions outside the supported rollout format still need source validation.
- **Most recent relevant commit** `Import local Codex usage into Overview`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 7 when assigned

1. Read the Claude Code milestone in [TASKS.md](TASKS.md), the provider and accounting contracts in [ARCHITECTURE.md](ARCHITECTURE.md), and `Tokenly/Providers/CodexImporter.swift` for the historical adapter interface.
2. Verify permitted Claude Code records against the product’s source and accounting requirements. Establish the semantics of cache reads, cache writes, token counts, workspace metadata, and request identity independently of Codex.
3. Add a read-only Claude Code adapter that uses the SQLite import repository. Test with synthetic fixtures and expose its activity distinctly from Codex. Keep unsupported formats and costs explicit.
4. Build and verify the integration, update the roadmap and handoff, commit, and push to private `origin`.
