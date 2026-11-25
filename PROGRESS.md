# Development handoff

- **Current milestone** Milestone 4 implementation is ready. Signed desktop widget verification is pending.
- **Last fully verified milestone** Milestone 2 — Overview Dashboard. The Milestone 3 system status-item smoke check is also pending.
- **Implemented** Small Provider Quota, medium Provider Quotas, and large Usage Overview widgets. The app shares a versioned demo snapshot with the extension through an App Group. The small and medium widgets support App Intents provider selection. Widgets show freshness and reset status and link to Providers or Overview.
- **Recently modified** `Tokenly/Widgets`, `Tokenly/WidgetShared`, `Tokenly/App/TokenlyApp.swift`, `Tokenly/App/WidgetSnapshotPublisher.swift`, `Tokenly/Domain/ProviderID.swift`, both entitlements files, the Xcode project, and the build script.
- **Build and test status** The app and extension sources compiled under the macOS 15.5 SDK for macOS 14. Local checks passed for snapshot round trips, corrupt and unsupported files, timeline transitions, provider configuration, project embedding, and matching entitlements. The layouts were inspected in isolated light and dark test windows. On macOS 26.3, the Providers URL launched the app and the Overview URL reopened a closed window.
- **Outstanding verification** This Mac lacks full Xcode and a valid signing identity. Build both targets with the same team and provisioned App Group, then verify extension discovery, editing widget selections, shared snapshot reads, and widget taps in the desktop gallery. Follow [README.md](README.md).
- **Most recent relevant commit** `Add native Tokenly widgets`. Run `git log -1 --format='%h %s' -- PROGRESS.md` for the commit hash.

## Start Milestone 5 when assigned

1. Read the Milestone 5 entry in [TASKS.md](TASKS.md), the storage plan in [ARCHITECTURE.md](ARCHITECTURE.md), and `Tokenly/Domain/Usage.swift`.
2. Add local SQLite storage in Application Support with versioned migrations and repository interfaces for normalized usage records. Preserve nullable counts, disjoint input buckets, and separate actual and estimated monetary values.
3. Make ingestion and checkpoint advancement transactional and deduplicate using provider plus validated request identity. Exercise persistence, retries, accounting, and migration behavior using synthetic XCTest fixtures.
4. Register new sources in both build paths where relevant, validate the milestone, update the roadmap and handoff, then commit and push to private `origin`.
