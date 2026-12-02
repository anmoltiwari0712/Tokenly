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
| `Tokenly/Providers` | Read-only historical usage adapters and live quota readers for supported provider interfaces. |
| `Tokenly/MenuBar` | Indicator formats and the native quota panel shared by the status item and Providers. |
| `Tokenly/Overview` | Overview metrics, interactive Swift Charts, and deterministic sample usage. |
| `Tokenly/App/WidgetSnapshotPublisher.swift` | Writes sanitized quota observations and requests widget timelines. |
| `Tokenly/WidgetShared` | Versioned snapshot, atomic file storage, widget kinds, and parsed app routes shared by both targets. |
| `Tokenly/Widgets` | Sandboxed WidgetKit extension with provider configuration, timelines, and small, medium, and large layouts. |

The shared `Tokenly` scheme builds the app and embeds the `TokenlyWidgets` extension. Both target macOS 14. The Command Line Tools build uses the same app sources and supports local development of the standalone window and menu bar.

The default window uses `RootSplitView` and `TokenlyStore`. One cancellable SQLite read resolves project attribution and groups recorded usage by provider, model, session, project, and period. The store refreshes when the agent, range, local day, calendar, or import revision changes. The Overview cards, Activity and Models explorers, estimates, insights, report summaries, and usage previews share the result. The Projects directory uses all-time aggregates and the detail screen has its own provider and range selection.

The Overview chart and Agent Mix use the same visible agents and measure from the snapshot. History is grouped by local hour for Today, day for trailing ranges, and month for All time. Daily and chart estimates use the same pricing catalog as project, model, and session estimates. The Activity heatmap groups scoped sessions by their last active calendar day. Recorded and priced coverage are distinct. Workspace CSVs export exact known counts and leave missing fields empty. Model and session exports use the selected period and agent, and toolbar exports on ledgers also apply the visible row filters.

The Providers page, sidebar, and HUD derive remaining allowances and reset times from the quota monitor. A stale or expired observation cannot supply a remaining percentage. Widget gallery previews use recorded workspace data and the actual WidgetKit extension uses its shared snapshots.

## Live quota monitoring

Tokenly asks the installed Codex CLI or the CLI bundled with ChatGPT for `account/rateLimits/read` using App Server over stdio. Codex manages its own sign-in. The client initializes the connection, sends the read request, and bounds the time and output it accepts from the subprocess. Tokenly stores only the normalized windows and local observation time. [Codex App Server rate limits](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)

The canonical Codex bucket provides primary and secondary windows when available. Each window keeps its own duration and Unix reset timestamp. Remaining allowance is 100 minus the reported usage percentage, with a floor of zero. The percentage describes included allowance within that window. [Codex CLI status implementation](https://github.com/openai/codex/blob/main/codex-rs/tui/src/status/rate_limits.rs)

Antigravity CLI 1.1.11 and later in the 1.x series exposes the built-in `/quota` command in headless JSON. The client uses the CLI’s existing sign-in, requires a successful reply with zero agent turns, and bounds subprocess time and output. Each bucket retains its identity, model group, remaining fraction, and reported reset. A full bucket with a past reset has no upcoming reset to show. [Antigravity CLI changelog](https://antigravity.google/docs/changelog?tab=cli)

Claude Code’s opt-in status-line command sends JSON to a headless Tokenly invocation. The capture retains only the documented five-hour and seven-day subscription percentages and reset timestamps in an atomic local file. Repeated UI repaints leave the observation time unchanged. The monitor checks the capture file about every 10 seconds and reads only bounded regular files without following symbolic links. Gemini CLI’s documented `/stats model` is interactive. Its documented headless JSON reports session metrics. [Claude Code status line](https://code.claude.com/docs/en/statusline#rate-limit-usage), [Gemini CLI quota and pricing](https://geminicli.com/docs/resources/quota-and-pricing/#check-usage-and-limits), [Gemini CLI headless mode](https://geminicli.com/docs/cli/headless/)

The app delegate owns the quota monitor so it continues while the main window is closed. It refreshes the CLI sources on launch, on demand, and approximately every five minutes or sooner at known reset and expiry boundaries. Each provider’s observation expires independently after 15 minutes. A failed refresh leaves that provider’s last observation subject to the same boundaries. At a reset boundary, the window’s value is withheld until another observation arrives. Native countdowns and timelines share the same snapshot. The compact surfaces use the smallest observed remaining percentage. The indicator and selected provider use `AppStorage`. When alerts are enabled and authorized, macOS notifications fire for observed crossings into 20% remaining and zero within the same fresh window.

## Storage and accounting

`SQLiteUsageRepository.open()` creates or opens `~/Library/Application Support/Tokenly/usage.sqlite` when the data engine is first used. It has a versioned schema, WAL journaling, and a separate connection per repository actor. Migrations run in a transaction and reject unknown schema versions. Overview filters persisted records by selected provider and date range. Demo fixtures remain a separate source. The app delegate starts one import loop at launch, with approximately 30 seconds between checks. Normal scans reuse the actor-owned SQLite connection and reset a prepared checkpoint query after each lookup so it retains no active cursor. Enabled providers are checked regardless of the active Overview filters or window state. The overview caches each provider’s date-range summaries and reaggregates when the recorded response count, day, or calendar changes. A failed import is retried on the next check, and completed file transactions are available immediately.

| Table | Contents |
| --- | --- |
| `usage_records` | One row per provider and validated request ID. Stores model, project, session, timestamp, source, reliability, nullable token buckets, and separate decimal-text cost and currency pairs. |
| `import_checkpoints` | One row per provider and source. Stores source version or fingerprint and committed position. |

Timestamp indexes support half-open date queries with provider, project, and model filters. `REAL` timestamps store Foundation reference-date seconds. Token totals track how many records reported each bucket. `knownTokens` sums the reported fresh input, cached input, cache creation, and output. Reasoning is reported separately as a subset of output. Costs are totalled exactly per currency and kept separate by type. Unavailable fields remain nullable, and numeric overflow returns an error.

The historical JSONL reader versions its checkpoint fingerprints. Changing the reader version replays retained files through the existing request identity checks. A partial-coverage marker survives unchanged scans and appends until the file is fully reprocessed. Comparing discovered source IDs with stored checkpoints identifies previously seen files absent from the current scan. The last import timestamp records a completed scan that inserted usage.

Collectors pass the checkpoint they read and the next position with each batch. Records and the checkpoint commit together. Concurrent imports with stale checkpoints must reread before proceeding. A retry ending at the stored checkpoint succeeds when all submitted requests are duplicates. A matched checkpoint with a changed source version supports source rotation. Empty batches can advance past skipped source rows. When a provider repeats a request across files, the first stored record wins. Collectors must scope request identifiers before ingestion when the source’s identifiers are local to a session or workspace.

## Project attribution

Database version 2 registers existing explicit workspace paths during migration and registers new paths in the same transaction as the import. An accessible directory inside a verified local Git checkout groups under the nearest root. A valid worktree or submodule marker identifies its own checkout. A workspace with no verified checkout keeps its standardized path. Paths in the imported records stay available even if a directory moves or becomes inaccessible. Stable UUIDs identify project rows independently of their names. Separate roots can share a display name.

A session assignment scoped to its provider and session ID takes precedence over recorded workspaces. It can designate a project, explicitly designate Unassigned, or be cleared to use the recorded attribution. Version 3 adds provider session metadata, used when a usage record lacks a workspace. Merge and restore update project redirects transactionally. Redirects resolve to the active project so reports and previously configured widgets follow a merge. Workspace attribution uses explicit metadata.

Reports read usage and corrections in a single SQLite snapshot. Each request contributes once to its effective project, provider, model, and calendar day. Requests without a session still contribute to project totals. The recent-first directory shows all-time input and output independently and uses provider-reported session activity for projects without token counts. Session details represent activity inside the selected date range. The dashboard and Project Tracker use the same checked aggregation. Estimates and actual spending stay separate by currency and remain unavailable without source coverage.

After each provider scan, the import loop checks committed request counts and workspace metadata changes directly. A change refreshes the project directory, any open report, and the weekly widget snapshot independently of Overview’s summaries.

The workspace Projects directory and its CSV use those live aggregates. The agent filter matches any agent associated with a project. Directory totals include all agents, and the detail view can filter its totals by agent and period. Refresh Projects runs the existing local import loop immediately and reloads the directory when the scan finishes.

## Provider adapters

`HistoricalUsageAdapter` imports local history asynchronously and reports diagnostics as files finish. The Codex adapter reads OpenAI rollouts in `sessions` and `archived_sessions` from the `0.171.0` CLI line. The installed `0.171.0-alpha.13.2` format was validated against local rollouts. It accepts only `token_usage_record` events with a valid response ID and matching thread ID. Session and turn counters are cumulative, so they do not contribute additional usage. [Codex response usage recording](https://github.com/openai/codex/blob/main/codex-rs/core/src/state/session.rs)

Fresh input equals reported input minus cache reads and cache writes. The cache buckets are recorded separately, as are total output and its reasoning subset. The importer requires the reported total to match input plus output. Workspace attribution comes from the matching turn context or the rollout header’s explicit working directory. SQLite keeps the standardized local project path for identity, and Overview displays its folder name. Missing model metadata and unavailable billing fields stay nullable. [Codex response parsing](https://github.com/openai/codex/blob/main/codex-rs/codex-api/src/sse/responses.rs), [OpenAI usage accounting](https://developers.openai.com/api/docs/guides/agents-api/observability)

Checkpoints store the byte offset of the last newline and a file identity and boundary fingerprint. Unchanged files skip parsing. Changed files recover earlier turn metadata before importing new lines. A replacement or failed fingerprint starts from the header again and relies on request deduplication. A final unterminated line waits for the next import. Discovery is restricted to rollout JSONL files in the Codex session directories. Prompt text and tool output are never written to Tokenly’s database.

The Claude Code adapter reads main-session transcripts in `projects/<project>/<session>.jsonl`. It accepts assistant messages from `2.1.97` onward in the `2.1` line, checks the session against the filename, and counts each API message ID once. Repeated blocks with conflicting counts in the same import batch are skipped. The importer resumes directly at the shared JSONL reader’s saved offset and uses the assistant row’s explicit `cwd` for workspace attribution. [Claude Code directory guide](https://code.claude.com/docs/en/claude-directory), [Claude Code changelog](https://code.claude.com/docs/en/changelog#2-1-97), [Claude Code usage tracking](https://code.claude.com/docs/en/agent-sdk/cost-tracking)

Claude reports fresh input, cache reads, and cache writes in disjoint fields. The adapter adds these input buckets to reported output. Missing cache counts stay nullable and make the reported total partial. The transcript supplies no separate reasoning count or billed total for this importer. [Claude prompt caching and token accounting](https://platform.claude.com/docs/en/build-with-claude/prompt-caching)

The Antigravity adapter reads the documented `brain/<conversationId>/.system_generated/logs/transcript.jsonl` files for Antigravity App, IDE, and CLI. It imports finalized model-generated planner responses with all three observed metering fields. The conversation UUID, step index, and UTC creation time identify a response. The creation time distinguishes reused indices, and the identity is the same for a conversation copied between roots. Parallel full exports, tool steps, checkpoints, and failed model responses are excluded. [Antigravity transcript locations](https://antigravity.google/docs/hooks)

For the metered transcript shape observed locally, `input_tokens` is the fresh-input count, independent of `cache_read_tokens`. In Google’s documented streaming example, the cache-read count can exceed fresh input, and thinking is a subset of reported output. Tokenly adds the separately reported fresh input, cache reads, and output to its recorded total. Separate cache writes and reasoning are unavailable in the observed transcripts. [Antigravity per-step usage examples](https://antigravity.google/docs/cli/headless/#streaming-json)

The locally verified Antigravity conversation index provides a UUID, workspace URI list, and last activity. Tokenly reads only those fields. It uses a read-only SQLite connection when the provider’s WAL and shared-memory files exist, and an immutable read for a stable checkpointed database. Busy or incomplete reads are retried on the next scan. A single explicit local filesystem URI can attribute existing transcript usage by provider and conversation UUID. Blank, conflicting, remote, and multi-workspace entries remain unassigned. A known workspace from an older IDE session still appears when its transcript provides no counts. [SQLite read-only WAL behavior](https://www.sqlite.org/wal.html#read_only_databases)

Gemini CLI (`gemini`) writes a separate session format from Antigravity. The adapter reads main-session `tmp/<project>/chats/session-*.jsonl` files under `~/.gemini` and the macOS sandbox runtime path `~/.cache/.gemini`, with an absolute `GEMINI_CLI_HOME` replacing the home directory when supplied. It validates the header against the session filename and uses the CLI-generated message UUID to deduplicate repeated message writes and copies. Rewinds and tool patches change conversation state while the original model usage remains in historical totals. An unmetered message can acquire usage in a later append. Legacy JSON and nested subagent files are outside this verified format. [Gemini CLI session management](https://geminicli.com/docs/cli/session-management/), [Gemini CLI recording implementation](https://github.com/google-gemini/gemini-cli/blob/v0.42.0/packages/core/src/services/chatRecordingService.ts)

Gemini’s prompt count includes cache reads. Fresh input is prompt minus cache reads plus tool-use prompt tokens. Normalized output includes candidates and thinking. The importer requires the additive counts to equal the source total and leaves cache writes and billing unavailable. A project directory is attributed only when its local `.project_root` marker is an absolute path whose SHA-256 hash matches the session header. [Gemini API token fields](https://ai.google.dev/api/generate-content#UsageMetadata), [Gemini CLI project hash](https://github.com/google-gemini/gemini-cli/blob/v0.42.0/packages/core/src/utils/paths.ts)

Local readers operate read-only and account for SQLite WAL, lock contention, incomplete records, unsupported versions, missing permissions, and retryable incremental imports.

## Pricing and billing

The thread-safe `PricingCatalog` resolves model rates in priority order: user-saved custom rates (`CustomPricingStore`), active exact model rules from the loaded `SchemaManifest` (verified with `Curve25519` Ed25519 signature when fetched/saved remotely), ordered prefix rules (`PrefixModelRule`), and the normalized November 2026 bundled baseline. Fresh input, cached input, and cache writes stay disjoint; `PricingCatalog.cacheSavings(_:)` measures prompt-cache avoidance against fresh-input pricing. The shortest documented write rate is assumed when a log supplies cache creation without a duration, and output includes reported reasoning. Missing buckets or unpriced models remain unavailable while `SettingsView` surfaces unpriced models for custom rate entry. Reports retain priced-request coverage and share the calculator across Finances, Overview, Projects, and widgets.

`BillingLedgerStore` serializes edits and atomically persists locally entered plan prices, recorded payments, API billing snapshots, and CSV-imported organization reports. Each balance snapshot has an observation timestamp, independent optional amounts, and an optional expiration. Organization costs, manual charges, and billing snapshots appear independently alongside API-equivalent estimates to avoid double counting. Currency preferences affect presentation and new entries while keeping original currencies intact.

Finances calculates monthly and annual scheduled plan expenditure by currency, including one-click presets for common individual plans, 30-day plan ROI multiples, and trailing prompt-cache savings. A plan compares its listed price with linked provider usage over a trailing calendar month or year when matching currency and coverage exist. Provider quota utilization uses the most-used fresh quota window, with its scope and duration displayed. Project values reuse effective attribution, including merges or corrections and the Unassigned bucket.

The connected account section retains only the read-only plan label or sign-in status from Codex and Claude Code, and the integer credits balance from Antigravity’s `/credits` command. [Codex App Server account API](https://learn.chatgpt.com/docs/app-server), [Antigravity CLI credits](https://antigravity.google/docs/cli/credits)

## Historical reports and insights

Reports reads the selected and preceding equal-length calendar periods in one SQLite read transaction. Ranges use local day boundaries and a half-open end, including across daylight saving changes. The provider filter applies before aggregation. Totals, daily buckets, and provider splits reuse recorded token coverage and cost accounting. Exports use the displayed snapshot, preserve the time zone and observation time, and omit request IDs, session IDs, paths, and provider source files. Print and PDF use AppKit’s print panel.

Insights uses the same report query with the effective project catalog and per-session aggregation. It reports recorded cache share with coverage, the top attributed project, and the highest estimated session value per currency. Week and month presets end on the last complete day. Percentage comparisons require complete token coverage and a nonzero previous period. Quota insights use observed percentages from fresh, unexpired provider windows.

## Local settings

Provider setup uses the existing defaults for enabled sources and can bind a provider to a user-selected, read-only security-scoped bookmark. A stale or inaccessible bookmark requires explicit reconnection. Pause stops scanning and retains a custom folder. Revoke clears the bookmark and pauses the provider until the user enables a folder again. Changing access cancels and drains the import task before restarting. Live quotas use a separate connection, and diagnostics display only counts and dates.

Clearing usage history pauses all import sources before deleting usage, checkpoints, and project tables in one SQLite transaction, then invalidates the dashboards and project widget snapshot. Explicitly resuming a source can import its history again. The app leaves provider source files and the finance ledger alone. Launch at login uses `SMAppService.mainApp`, and quota alerts share the authorization and preference used by the menu bar.

## Widget data flow

The publisher atomically writes `widget-snapshot.json` to the configured App Group when quota or project observations change. Version 4 adds project UUIDs, display names, seven local calendar days of totals, coverage, and observed estimated values. It includes project redirects for prior widget selections. Workspace paths, individual sessions, and model names stay in the app. Weekly project data expires at local midnight, and Tokenly republishes after local usage, attribution, calendar, or timezone changes. The gallery’s labeled preview uses sample data. The large overview widget’s live usage summary remains unavailable. App Group membership uses the same `TOKENLY_APP_GROUP` setting in both signed targets.

The extension shows unavailable data for a missing, unreadable, or incompatible snapshot. It schedules timeline entries at reset and stale boundaries and receives reload requests after the app writes a new observation. WidgetKit determines actual delivery timing. App Intents configures provider and project selections. The app routes `tokenly://providers`, `tokenly://overview`, and `tokenly://projects/<UUID>` to the standalone window.

## Agent Keep-Awake and Focus Mode

`AgentWakeController` manages Tier 1 macOS power assertions (`IOPMAssertionCreateWithName` with `kIOPMAssertionTypePreventUserIdleDisplaySleep`) evaluated cleanly through `AgentWakePolicy`. It supports `Off`, `Auto when agents run` (detecting active `codex`, `claude`, `agy`, and `gemini` processes via `proc_pidpath`/`proc_name` while ignoring Tokenly's own brief child probes by comparing `proc_bsdinfo.pbi_ppid`, plus transcript-activity grace windows), and timed manual holds (`30m`, `1h`, `2h`, or indefinite). AC-power-only enforcement and a configurable battery safety floor read `IOPSCopyPowerSourcesInfo` to avoid draining laptops below threshold. Optional completion alerts notify via `UNUserNotificationCenter` when all running agent processes exit.

`BuilderFocusEngine` inspects fresh, unexpired quota windows inside `QuotaMonitor` and ranks underutilized quotas approaching their 5-hour sprint reset or weekly reset (`FocusNudge`), respecting optional wrap-around quiet hours and per-window notification deduplication.

## Ambient HUDs, Dev Server Ports & Licensing

`ScreenEdgeHUDController`, `NotchHUDController`, and `DesktopWidgetManager` render shared read-only quota meters (`CompactProviderMeterRow`, `ProviderBrandLogo`) and `DevPortsStripView` inside borderless `NSPanel` windows synchronized with `NSApp.appearance`. `DevPortParser` parses `/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN -F pcn` off the main actor inside `AgentWakeController`, filtering system daemons and verifying `pbi_uid == getuid()` before allowing a user-triggered `SIGTERM` stop.

`LicenseController` anchors `TrialLicenseState` (`firstLaunchAt`, `activatedKey`, `activatedEmail`) in the macOS Keychain (`com.tokenly.app.license`). `LicenseEvaluator` evaluates a 48-hour trial window and verifies either configured remote HTTPS activation keys or signed offline `TKN1.` `Curve25519` Ed25519 payloads. Direct distribution `.dmg` archives are packaged by [scripts/package-dmg.sh](scripts/package-dmg.sh).
