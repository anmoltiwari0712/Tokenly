# Development handoff

- **Current milestone** Milestone 5 is complete. Await an assignment for Milestone 6.
- **Last completed milestone** Milestone 5 — Persistence and Data Engine.
- **Implemented** Local SQLite storage with versioned migrations, half-open date queries, and checked token and currency totals. Imports deduplicate by provider and request ID, verify the expected checkpoint, and commit records and position together. Overview still uses demo data.
- **Recently modified** `Tokenly/Persistence`, `Tests/TokenlyDataTests`, `Package.swift`, the Xcode project, the local build script, and project documentation.
- **Build and test status** The Command Line Tools app build passed and launched to Overview. Seven tests passed using synthetic records and temporary SQLite files in Swift Testing. They covered reopening, filters, replays and source rotation, rollback and concurrent imports, migration failures, and accounting. The same test source uses XCTest with full Xcode.
- **Outstanding verification** The XCTest runner and signed Xcode builds still require full Xcode. Milestone 3’s system status-item check and Milestone 4’s signed widget gallery checks remain open.
- **Most recent relevant commit** `Add SQLite usage storage and accounting`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 6 when assigned

1. Read the Codex integration in [TASKS.md](TASKS.md) and the provider and accounting contracts in [ARCHITECTURE.md](ARCHITECTURE.md).
2. Confirm which Codex sources are permitted for read-only use. Verify source versions, per-request and cumulative counters, request identity, and workspace provenance before normalizing usage.
3. Add a Codex adapter that produces `UsageRecord` batches with source versions and checkpoints. Use `UsageImportRepository` for atomic advancement. Add synthetic fixtures for accounting, identity, retries, and unsupported formats.
4. Connect verified Codex totals to Overview using `UsageRepository`. Keep demo data labeled and isolated. Validate the build and collector tests, update the roadmap and handoff, commit, and push to private `origin`.
