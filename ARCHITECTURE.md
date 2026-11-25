# Architecture

## Implemented foundation

| Source | Responsibility |
| --- | --- |
| `Tokenly/App/TokenlyApp.swift` | Main window and menu bar scenes, shared sidebar state, and app lifecycle. |
| `Tokenly/App/MainWindowView.swift` | Native split view, sidebar selection binding, and Overview range state. |
| `Tokenly/App/SidebarPage.swift` | Sidebar destinations, labels, and SF Symbols. |
| `Tokenly/Design/TokenlyPalette.swift` | System-aware color palette. The branded green is the dark appearance accent. Light appearance uses a darker green for contrast and semantic system surfaces. |
| `Tokenly/Domain` | Codable, Sendable provider identifiers, normalized usage records, token buckets, reliability, and currency amounts. Domain code depends only on Foundation. |
| `Tokenly/Persistence` | SQLite migration, normalized records and queries, atomic imports, and checked token and cost totals. |
| `Tokenly/MenuBar` | Quota snapshots, local demo feed, indicator formats, and native quota panel. |
| `Tokenly/Overview` | Overview metrics, interactive Swift Charts, and deterministic sample usage. |
| `Tokenly/App/WidgetSnapshotPublisher.swift` | Converts app-side demo usage and quotas to the extension’s display schema, writes it, then requests timelines. |
| `Tokenly/WidgetShared` | Versioned snapshot, atomic file storage, widget kinds, and parsed app routes shared by both targets. |
| `Tokenly/Widgets` | Sandboxed WidgetKit extension with provider configuration, timelines, and small, medium, and large layouts. |

The shared `Tokenly` scheme builds the app and embeds the `TokenlyWidgets` extension. Both target macOS 14. The Command Line Tools build uses the same app sources and supports local development of the standalone window and menu bar.

Overview uses isolated Foundation fixtures with 90 days of sample history ending on the local day the view opens. Range totals and chart buckets come from the same entries. Today groups by hour, 7 and 30 days group by day, and All time groups in seven-day intervals. Trailing ranges include today. Spending and API-equivalent estimates follow the selected range. Credits show the current sample balance. These fixtures use their own entry type and stay outside normalized provider records.

The app owns an in-memory quota snapshot shared by the status item and its panel. Refresh replaces the snapshot with local demo data. Native timer text displays countdowns and the panel updates at reset boundaries. The indicator format and selected provider use `AppStorage`. Panel actions set the shared sidebar selection and open the existing `main` window. Closing the last window keeps the app running for menu bar access.

## Storage and accounting

`SQLiteUsageRepository.open()` creates or opens `~/Library/Application Support/Tokenly/usage.sqlite` when the data engine is first used. It has a versioned schema, WAL journaling, and a separate connection per repository actor. Migrations run in a transaction and reject unknown schema versions. The Overview still reads the demo fixtures until a provider is connected.

| Table | Contents |
| --- | --- |
| `usage_records` | One row per provider and validated request ID. Stores model, project, session, timestamp, source, reliability, nullable token buckets, and separate decimal-text cost and currency pairs. |
| `import_checkpoints` | One row per provider and source. Stores source version or fingerprint and committed position. |

Timestamp indexes support half-open date queries with provider, project, and model filters. `REAL` timestamps store Foundation reference-date seconds. Token totals track how many records reported each bucket. `knownTokens` sums the reported fresh input, cached input, cache creation, and output. Reasoning is reported separately as a subset of output. Costs are totalled exactly per currency and kept separate by type. Unavailable fields remain nullable, and numeric overflow returns an error.

Collectors pass the checkpoint they read and the next position with each batch. Records and the checkpoint commit together. Concurrent imports with stale checkpoints must reread before proceeding. A retry ending at the stored checkpoint succeeds when all submitted requests are duplicates. A matched checkpoint with a changed source version supports source rotation. Empty batches can advance past skipped source rows. When a provider repeats a request across files, the first stored record wins. Collectors must scope request identifiers before ingestion when the source’s identifiers are local to a session or workspace. Project aliases and corrections are planned for Milestone 11.

## Planned provider adapter

Define the Swift adapter protocol alongside the first real integration. The interface should identify the provider and declare supported capabilities, with cancellable asynchronous operations for historical ingestion and quota or billing snapshots where supported. Historical reads deliver normalized request records, an updated checkpoint, and diagnostics for discovered, parsed, skipped, duplicate, and unsupported records. Report connection state and data reliability. Capabilities describe historical tokens, quota percentages, exact remaining tokens, resets, models, sessions, workspaces, actual API spending, and promotional credits independently.

Local readers operate read-only and account for SQLite WAL, lock contention, incomplete records, unsupported versions, missing permissions, and retryable incremental imports. For Antigravity, validate whether `~/.gemini/antigravity/conversations/` and the candidate tables `trajectory_meta`, `steps`, `gen_metadata`, and `trajectory_metadata_blob` are present and permitted. Validate any Protobuf metadata encoding, field semantics, request identities, and workspace provenance against actual samples before enabling extraction.

## Widget data flow

On launch and manual quota refresh, the app's publisher writes `widget-snapshot.json` atomically to the configured App Group. The versioned schema carries only provider IDs, percentage allowances, reset times, the update time, and demo usage aggregates with a project display name. App Group membership uses the same `TOKENLY_APP_GROUP` setting in both signed targets.

The extension reads the last valid snapshot and shows an unavailable state when the file is missing, unreadable, or from an unsupported version. Gallery previews have separate labeled sample data. Freshness expires after an hour, and allowances that reach their reset time show that a refresh is needed. Timeline entries group nearby transitions into five-minute intervals and wait for app-driven reloads after the last transition. The small and medium widgets configure providers through App Intents. The app routes `tokenly://providers` and `tokenly://overview` to the standalone window.
