# Architecture

## Implemented foundation

| Source | Responsibility |
| --- | --- |
| `Tokenly/App/TokenlyApp.swift` | Main window and menu bar scenes, shared sidebar state, and app lifecycle. |
| `Tokenly/App/MainWindowView.swift` | Native split view, sidebar selection binding, and Overview range state. |
| `Tokenly/App/SidebarPage.swift` | Sidebar destinations, labels, and SF Symbols. |
| `Tokenly/Design/TokenlyPalette.swift` | System-aware color palette. The branded green is the dark appearance accent. Light appearance uses a darker green for contrast and semantic system surfaces. |
| `Tokenly/Domain/Usage.swift` | Codable, Sendable provider identifiers, normalized usage records, token buckets, reliability, and currency amounts. Domain code depends only on Foundation. |
| `Tokenly/MenuBar` | Quota snapshots, local demo feed, indicator formats, and native quota panel. |
| `Tokenly/Overview` | Overview metrics, interactive Swift Charts, and deterministic sample usage. |
| `Tokenly/App/WidgetSnapshotPublisher.swift` | Converts app-side demo usage and quotas to the extension’s display schema, writes it, then requests timelines. |
| `Tokenly/WidgetShared` | Versioned snapshot, atomic file storage, widget kinds, and parsed app routes shared by both targets. |
| `Tokenly/Widgets` | Sandboxed WidgetKit extension with provider configuration, timelines, and small, medium, and large layouts. |

The shared `Tokenly` scheme builds the app and embeds the `TokenlyWidgets` extension. Both target macOS 14. The Command Line Tools build uses the same app sources and supports local development of the standalone window and menu bar.

Overview uses isolated Foundation fixtures with 90 days of sample history ending on the local day the view opens. Range totals and chart buckets come from the same entries. Today groups by hour, 7 and 30 days group by day, and All time groups in seven-day intervals. Trailing ranges include today. Spending and API-equivalent estimates follow the selected range. Credits show the current sample balance. These fixtures use their own entry type and stay outside normalized provider records.

The app owns an in-memory quota snapshot shared by the status item and its panel. Refresh replaces the snapshot with local demo data. Native timer text displays countdowns and the panel updates at reset boundaries. The indicator format and selected provider use `AppStorage`. Panel actions set the shared sidebar selection and open the existing `main` window. Closing the last window keeps the app running for menu bar access.

## Planned storage and accounting

Milestone 5 will create a versioned SQLite database in Application Support. The preliminary schema tracks the following data. Use a migration once the columns and constraints are validated against ingestion needs.

| Table | Intended contents |
| --- | --- |
| `usage_records` | Provider, validated request ID, model, project, session, timestamp, source, and reliability. Nullable fresh input, cached input, cache creation, output, and reasoning counts. Separate optional estimated and actual amounts with currency codes. |
| `import_checkpoints` | Provider and source identity, source version or fingerprint, and committed ingestion position. Advance with the matching usage writes in one transaction. |
| `projects` | Stable identity, canonical workspace metadata, and user corrections or merges once project management is introduced. |

Use the provider plus validated request identity as the uniqueness boundary. Normalize source-local request identifiers with a verified scope when required. Conversation and generation-group IDs alone are insufficient. Establish query indexes for timestamp and project or provider time ranges as needed. Use integer token counts and lossless decimal values for money. Unknown values stay nullable. Fresh, cached, and cache-creation input counts are disjoint when known. Reasoning is a subset of normalized output and is excluded from an additional sum. Add provider-specific tests before exposing totals.

## Planned provider adapter

Define the Swift adapter protocol alongside the first real integration. The interface should identify the provider and declare supported capabilities, with cancellable asynchronous operations for historical ingestion and quota or billing snapshots where supported. Historical reads deliver normalized request records, an updated checkpoint, and diagnostics for discovered, parsed, skipped, duplicate, and unsupported records. Report connection state and data reliability. Capabilities describe historical tokens, quota percentages, exact remaining tokens, resets, models, sessions, workspaces, actual API spending, and promotional credits independently.

Local readers operate read-only and account for SQLite WAL, lock contention, incomplete records, unsupported versions, missing permissions, and retryable incremental imports. For Antigravity, validate whether `~/.gemini/antigravity/conversations/` and the candidate tables `trajectory_meta`, `steps`, `gen_metadata`, and `trajectory_metadata_blob` are present and permitted. Validate any Protobuf metadata encoding, field semantics, request identities, and workspace provenance against actual samples before enabling extraction.

## Widget data flow

On launch and manual quota refresh, the app's publisher writes `widget-snapshot.json` atomically to the configured App Group. The versioned schema carries only provider IDs, percentage allowances, reset times, the update time, and demo usage aggregates with a project display name. App Group membership uses the same `TOKENLY_APP_GROUP` setting in both signed targets.

The extension reads the last valid snapshot and shows an unavailable state when the file is missing, unreadable, or from an unsupported version. Gallery previews have separate labeled sample data. Freshness expires after an hour, and allowances that reach their reset time show that a refresh is needed. Timeline entries group nearby transitions into five-minute intervals and wait for app-driven reloads after the last transition. The small and medium widgets configure providers through App Intents. The app routes `tokenly://providers` and `tokenly://overview` to the standalone window.
