# Tokenly engineering and product handover

**1 December 2026 · main · application baseline `21d7658`**

Tokenly is a local-first macOS app for developers who use more than one AI coding agent. It answers four different questions: how many tokens did my tools record, which projects and models used them, how much allowance do I have left, and what did I actually pay? The intended release is a paid Mac app distributed directly to customers. The repository contains a working development app. Signed beta distribution, purchase, activation, and updates still have open release milestones.

**Where to resume.** Milestone 19, Verified Finances, is active. The redesigned app can reach the billing connectors and display daily costs. The immediate product decision is whether to add an optional Gmail receipt importer for personal subscriptions. The owner wants a key-free experience. Reading a mailbox introduces an additional permission and has been proposed, but approval and implementation are pending. Independently, one real Claude Code transcript would allow the team to finish Milestone 18. The owner likes the current UI. Carry these changes through the existing Finances page and sheet.

**Jump to** [Build and run](#1-first-hour-in-the-repository) · [User-facing features](#2-what-the-user-can-do-today) · [Source map](#3-where-to-change-the-code) · [Token accounting](#4-how-a-token-reaches-the-dashboard) · [Provider evidence](#5-provider-support-and-strength-of-evidence) · [Finances](#6-finances-and-the-pending-google-sign-in-decision) · [Diagnostics](#7-local-data-and-safe-diagnostics) · [Milestones](#8-milestones-open-work-and-acceptance)

## 1. First hour in the repository

1. Read the [current handoff](PROGRESS.md#current-handoff), [paid release milestones](TASKS.md#paid-release-milestones), and [contributor instructions](AGENTS.md). Use the [product brief](PRODUCT.md) for intent and the [architecture notes](ARCHITECTURE.md) for provider contracts, field semantics, and evidence.
2. Check the branch and working tree. The private remote is `https://github.com/anmoltiwari0712/Tokenly.git`. The snapshot in this document is anchored to an application commit so a later developer can distinguish newer work.
3. Build and launch the standalone app. Start at Overview, open a project, click a provider’s import status in Settings, then open **Finances → Billing connections**. These four paths cover the main data flow, the recovery UI, and the active milestone.
4. Run the data tests. Use the Xcode build separately when the task touches the widget extension, signing, entitlements, or distribution.

From the repository root on a Mac with Command Line Tools:

```sh
git status --short --branch
sh scripts/build-local.sh
open .build/local/Tokenly.app
swift test --disable-xctest --enable-swift-testing
```

Quit an already-running copy before opening the rebuilt bundle. The script produces an ad hoc signed app with the window and menu bar companion. The Swift package builds the data layer and synthetic tests. A passing package suite alone does not exercise the macOS UI or install a desktop widget.

For the full app and embedded WidgetKit extension, use Xcode 16 or newer, the Tokenly scheme, and My Mac. Both targets support macOS 14 and later. Select the same Apple team for both targets and configure their shared App Group. The [build and release instructions](README.md) cover the bundle ID, App Group, archive, and notarization settings.

```sh
xcodebuild -project Tokenly.xcodeproj -scheme Tokenly -destination 'platform=macOS' -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Tokenly.app
```

## 2. What the user can do today

| Surface | Implemented behavior | Detail that matters when continuing |
| --- | --- | --- |
| Overview | Filter by agent and period. Inspect input, output, responses, and active projects. Switch between trend and stacked Agent Split, change the measure, isolate agents, and navigate to ranked projects and models. | Recorded tokens, response counts, and estimated USD each have their own series. Today uses hourly buckets, trailing periods use days, and All time uses months. Test all three measures when touching the chart. |
| Providers | See observed allowance windows, remaining percentages, reset times, lifetime recorded usage, connection guidance and a manual quota refresh. | An agent can have token history with no live quota, or a fresh quota with no token history. One provider can have several simultaneous windows. |
| Projects | Browse a recent-first directory, switch between cards and rows, refresh imports, and drill into one project’s usage, agents, models, heatmap and sessions. Imports also refresh automatically. | The directory uses all-time project aggregates. Filtering the directory by agent includes projects that used that agent. The selected project’s detail can narrow its totals to one agent and period. A multi-agent project must retain both contributions. |
| Activity | Find sessions by agent, date, or search; inspect recorded usage and cache details. The heatmap can narrow the session list by last active day. | Session identifiers are scoped by provider. A heatmap of session activity and a daily chart of response timestamps answer different questions. |
| Models | Compare model distribution, explore the model-by-agent matrix, search the ledger, and inspect model totals. | A model and the tool that invoked it are different dimensions. In particular, Antigravity and Gemini CLI have independent histories. |
| Finances | View estimated API-equivalent value, a projected run rate, a subscription benchmark, and direct charges. The Billing connections button opens the financial overview with Plans, Spending, Value, and Connections. | The sheet exposes plan management, balances, project value, imports and live connections. Real-account reconciliation remains open. See section 6. |
| Insights | Inspect unassigned usage, cache share and observed quota insights; follow the relevant action back to sessions, models or providers. | The current selection and available source coverage determine which insights can be shown. |
| Reports | Export model, session and project CSV ledgers. Toolbar exports on filtered ledgers use visible rows. | The current Reports route presents CSV downloads. Separate historical comparison, JSON and print/PDF implementations exist in the repo. Verify their navigation path before promising them on the current page. |
| Widgets and menu bar | Preview usage and quotas in the window, inspect the menu bar HUD, and configure provider and project widgets in an appropriately signed build. | Desktop widgets consume a sanitized App Group snapshot. The in-app gallery and the installed extension have different data paths. Desktop installation and lifecycle checks are still release work. |
| Settings | Change appearance, get Claude status-line setup, inspect per-provider telemetry, see the last check and last import of new usage, and reselect a history folder. | The last check may advance while the last import stays the same. Open the status under lifetime tokens to investigate skipped, missing, unsupported, or unmetered history. |

The approved visual language uses compact cards, tabular digits, slate surfaces, consistent agent colors, accessible controls, and light and dark appearances. The earlier TypeScript design was a visual reference. The product is native SwiftUI. For layout work, use the [UI acceptance checklist](TASKS.md#ui-enhancement-handoff) and check narrow, wide, and full-screen windows, keyboard use, hit targets, and both appearances.

## 3. Where to change the code

| Starting point | Responsibility |
| --- | --- |
| [TokenlyApp.swift](Tokenly/App/TokenlyApp.swift), [MainWindowView.swift](Tokenly/App/MainWindowView.swift), [RootSplitView.swift](Tokenly/App/RootSplitView.swift) | App lifecycle and long-lived monitors, wiring into the window, sidebar destinations, toolbar and URL routing. Start here to identify the view a customer actually opens. |
| [TokenlyStore.swift](Tokenly/App/TokenlyStore.swift), [WorkspaceAnalytics.swift](Tokenly/Persistence/WorkspaceAnalytics.swift) | Query scope and the filtered workspace snapshot shared by the main dashboard. The store reloads when agent, range, local day/calendar, or import revision changes. |
| [OverviewView.swift](Tokenly/App/OverviewView.swift), [ProvidersView.swift](Tokenly/App/ProvidersView.swift), [ProjectsView.swift](Tokenly/App/ProjectsView.swift), [ActivityView.swift](Tokenly/App/ActivityView.swift), [ModelsView.swift](Tokenly/App/ModelsView.swift) | Active workspace pages. Follow navigation into project and session detail components before changing a shared control. |
| [AnalysisViews.swift](Tokenly/App/AnalysisViews.swift), [BillingDashboard.swift](Tokenly/App/BillingDashboard.swift), [BillingEditors.swift](Tokenly/App/BillingEditors.swift) | Redesigned analysis and preference pages, financial overview sheet, credential entry and manual billing forms. The route from the new Finances page to the existing billing sheet was restored in M19. |
| [RecordedOverview.swift](Tokenly/Overview/RecordedOverview.swift), [HistoricalJSONLImport.swift](Tokenly/Providers/HistoricalJSONLImport.swift), [HistoricalJSONLFile.swift](Tokenly/Providers/HistoricalJSONLFile.swift), [ProviderAccess.swift](Tokenly/App/ProviderAccess.swift) | Background import orchestration, import status, incremental file reading, access and read-only folder bookmarks. |
| [Usage.swift](Tokenly/Domain/Usage.swift), [UsageTotals.swift](Tokenly/Persistence/UsageTotals.swift), [Pricing.swift](Tokenly/Domain/Pricing.swift) | Normalized request, missing-field coverage, checked aggregation, and the versioned model pricing catalog. |
| [SQLiteUsageRepository.swift](Tokenly/Persistence/SQLiteUsageRepository.swift), [SQLiteProjects.swift](Tokenly/Persistence/SQLiteProjects.swift), [ProjectAnalytics.swift](Tokenly/Persistence/ProjectAnalytics.swift) | Migrations, transactional checkpoints, request deduplication, workspace identities, session assignments, merge redirects and project aggregates. |
| [QuotaMonitor.swift](Tokenly/App/QuotaMonitor.swift), [LiveBillingMonitor.swift](Tokenly/App/LiveBillingMonitor.swift), [BillingLedger.swift](Tokenly/Persistence/BillingLedger.swift) | Separate lifecycles for allowance observations, live billing reports, and persistent local financial entries. |
| [WidgetSnapshotPublisher.swift](Tokenly/App/WidgetSnapshotPublisher.swift), [WidgetShared](Tokenly/WidgetShared), [Widgets](Tokenly/Widgets) | Publish a minimal snapshot, share its schema and routes, and render WidgetKit timelines. |
| [Tests/TokenlyDataTests](Tests/TokenlyDataTests) | Synthetic accounting, provider parsing, storage, project attribution, report/export, quota and billing regression tests. |

Several generations of dashboard views coexist. A historical handoff can correctly describe a component that the redesigned route no longer presents. Trace from `RootSplitView` before editing a similarly named file or telling a user where to click.

## 4. How a token reaches the dashboard

1. **Discover.** The app-owned import loop scans enabled local provider roots at launch and roughly every 30 seconds while the app runs. Changing the Overview filter changes the query. Collection continues for other enabled sources. Projects can request an immediate scan.
2. **Read and validate.** Each adapter recognizes particular records, versions and identities. It normalizes the provider’s counts at ingestion. A newline-terminated record can be committed; an incomplete tail waits for a later scan. The bounded reader reports oversized lines as skipped.
3. **Commit once.** SQLite stores normalized usage metadata and the source checkpoint in a transaction. The request key combines provider and validated request identity. A crash, retry or copied source must not add a second chargeable response to the ledger.
4. **Attribute.** Explicit workspace metadata and verified provider session metadata associate usage with projects. A session correction or project merge can change the effective project. A session with ambiguous workspace evidence stays Unassigned. A known older workspace may appear in the directory with unavailable token totals.
5. **Aggregate and present.** A consistent read produces scoped provider, model, session, project and time aggregates. Charts, inspectors and exports draw from those aggregates. Exports retain exact known counts even when a card abbreviates the display.

**Accounting example.** Suppose a Codex response reports 1,000 input tokens including 700 cache reads and 100 cache writes, plus 150 output tokens including 40 reasoning tokens. The normalized buckets are 200 fresh, 700 cached, 100 cache creation and 150 output. The total is **1,150**. Adding reasoning again would overcount by 40. This example is synthetic. Other adapters have different source semantics.

**Missing values.** Zero means the source reported zero. Missing means the source could not establish the field. Some totals cover only the requests or buckets with known counts. Carry that coverage into labels, filters, prices and exports. A missing price, unknown workspace or expired quota observation is also meaningful to the user.

**Recovery after provider updates.** Checkpoints record position and a versioned fingerprint. A replaced file or a reader-version change can trigger replay of retained history. Existing validated request identities deduplicate the replay. Settings surfaces partial coverage, including skipped records carried forward on unchanged files. If a provider changes its format, examine the new semantics, add a synthetic fixture, update the adapter, and exercise replay against an older checkpoint. Replay can recover previously missed records. Previously stored identities use first-write semantics. Correcting already-stored wrong amounts would need an explicit repair strategy.

## 5. Provider support and strength of evidence

| Agent | Local source and identity | Counts and project attribution | Quota and verification |
| --- | --- | --- | --- |
| Codex | Supported OpenAI rollout JSONL in `sessions` and `archived_sessions`; the reader recognizes the `0.171.0` CLI line and validated `token_usage_record` response IDs. Cumulative summary events are excluded. | Subtract cache reads and writes from input to get fresh input. Output includes reasoning. Resolve workspace from turn context or session header. | App Server supplies available rate-limit windows. Real response identities and token buckets matched in M18. The inspected oversized records were compaction events. |
| Antigravity | App, IDE and CLI conversation roots. The adapter reads completed model planner responses in the conversation transcript. Conversation UUID, step index and creation time identify a response. | Fresh input and cache reads are disjoint. Separate cache writes and reasoning are unavailable in the supported transcript. A conversation index can link one explicit local workspace to its session. | The signed-in CLI can expose model-group windows, reset times and a separate AI credit balance. Metered records matched in M18. Some completed responses lacked full token counts; total consumption for those is unknown. |
| Gemini CLI | Supported main-session JSONL under the Gemini temporary project directories. The header and message UUID identify the session and metered response. | Fresh input is prompt input less cache reads plus tool input. Output includes candidates and reported thinking. The project marker must agree with the session’s project hash. | The UI guides eligible users to the CLI’s interactive quota command. Metered session records matched in M18. Legacy files and nested subagents are outside the verified history format. |
| Claude Code | Main-session `projects/<project>/<session>.jsonl`. The reader supports finalized assistant usage in the `2.1` line from `2.1.97` and deduplicates message IDs. | Fresh input, cache reads and writes are separate. Missing cache fields retain partial coverage. Output is reported; separate reasoning is unavailable. Explicit working directory supplies workspace attribution. | Eligible signed-in sessions can send quota percentages and resets through a status-line bridge. Parser and status handling have synthetic coverage. A real metered main-session comparison is outstanding. |

**What the M18 audit established.** An independent read of retained records reconciled three agents against Tokenly’s database, including missing fields. Project membership for a project built with both Codex and Antigravity agreed with the underlying workspace evidence. A new Codex response appeared after the next automatic import. These checks establish correctness for the sampled formats and records; they do not establish a provider’s lifetime consumption across devices, deleted history, or unsupported versions. Real transcripts, request IDs and customer totals stay outside the repository.

**Quota freshness.** Historical usage and live allowances have separate clocks. Codex and Antigravity observations refresh at launch, on demand, roughly every five minutes, and around reset boundaries. The monitor expires observations after 15 minutes. Claude’s capture has its own polling path. A reset timestamp or remaining percentage belongs to a particular window. Keep stale and expired values unavailable until refreshed.

## 6. Finances and the pending Google sign-in decision

The key distinction for this milestone is what the user wants to measure. A subscription receipt answers “what did I pay for this plan?” An organization report answers “what API charges accumulated during these billing days?” A model estimate answers “what would this recorded usage cost at the catalog rates?” The same developer may have all three.

| Financial data | Existing implementation and limits |
| --- | --- |
| Subscription commitment and value | Users can enter plans, amounts, currency and renewal information. Scheduled monthly/annual commitments and same-currency comparisons are supported. A value multiple needs an unambiguous paid plan and covered usage. Free/promotional plans, multiple plans for one provider and partial pricing need explicit handling. |
| API-equivalent estimates | Versioned model rates price known disjoint token buckets in USD. The catalog has an explicit baseline and model coverage. Changes to prices or unsupported models require maintenance. Expose priced-response coverage. Avoid presenting estimates as savings or invoices. |
| Manual API balances and payments | Timestamped snapshots can hold balances, promotional credits, caps and expiration. The ledger also holds entered charges and an imported OpenAI organization report. Original currencies remain intact. |
| OpenAI API organization costs | The live connector uses organization billing authorization via an Admin API key. The sheet stores a verified connection in Keychain. OpenAI organization costs and the ChatGPT/Codex plan label come from separate sources. |
| Claude Console organization costs | Admin sign-in through Anthropic’s CLI or an authorized billing key. Normalize fractional cents, preserve scope before credits, and require completed UTC daily buckets. A Claude Code user session alone does not establish Console billing access. |
| Google Cloud and Gemini API costs | Developer-provisioned desktop OAuth, browser consent, PKCE, and a state-validated loopback callback. Read-only Cloud Billing and BigQuery permissions discover accessible billing accounts and existing exports. The standard export reader preserves pre-credit charges, signed credits and net amounts by currency and UTC day. Discovery and row counts are bounded. A billing account without a readable export has unavailable spending. |
| Detected personal account information | A Codex plan label, a Claude sign-in indication or an Antigravity AI credit balance may be available locally. None establishes the subscription price paid, currency of payment or next invoice. |

**Current owner request.** A personal user should be able to connect their Google account and understand AI expenses without first creating an organization key. Google OAuth can authorize Google resources within granted scopes. Using the same Gmail address at multiple vendors does not grant Tokenly access to their billing APIs. The existing build reported an unconfigured Google desktop OAuth client and had no saved Tokenly billing connections at the M19 check.

**Decision awaiting the owner.** An optional Gmail receipt importer could cover personal subscription payments received in the connected mailbox. It would require additional mailbox consent beyond Cloud Billing access. Receipt coverage depends on which inbox received the receipts. This is a product proposal; there is no Gmail collector, requested mailbox scope, or receipt-derived spending in the application. Before implementing it, agree on consent, data retained locally, review of uncertain matches, refunds and duplicate receipts, and how overlapping API and receipt records will be displayed. Organization billing should remain available to users who actually need it. The latest conversation did not authorize broadening the existing OAuth grant.

**Where to work.** The credential and account flows live in [BillingAccountSignIn.swift](Tokenly/Providers/BillingAccountSignIn.swift). Provider report parsing is in [LiveBillingClient.swift](Tokenly/Providers/LiveBillingClient.swift) and [GoogleCloudBilling.swift](Tokenly/Providers/GoogleCloudBilling.swift). Read [BillingTests.swift](Tests/TokenlyDataTests/BillingTests.swift) before changing conversions or pagination. Only the registered public client ID belongs in `TOKENLY_GOOGLE_OAUTH_CLIENT_ID` at build time. End-user credentials belong in the app’s authorization flow and Keychain.

## 7. Local data and safe diagnostics

| Location | Contents and handling |
| --- | --- |
| Provider-owned history directories | Read-only inputs. Use the folder picker to repair access or select a moved root. Preserve original files when diagnosing parser behavior. |
| `~/Library/Application Support/Tokenly/usage.sqlite` | Usage metadata, checkpoints and project attribution. SQLite uses WAL. Use read-only access for an audit; copying a live database file without its committed WAL state can produce a misleading comparison. |
| `~/Library/Application Support/Tokenly/billing-ledger.json` | Local plan entries, charges, snapshots and saved report data. Ledger writes are serialized and atomic. Keep personal values and copies out of Git. |
| macOS Keychain and preferences | Billing connection secrets go in Keychain. Preferences and access state include settings, applicable folder bookmarks and import timestamps. Keep credentials out of logs, fixtures, screenshots and issue text. |
| App Group snapshot | Widgets receive sanitized aggregates and observations. Paths, raw transcripts and individual requests stay out of the extension. Missing, incompatible or expired snapshots must have an explicit UI state. |

**When a number looks wrong**, capture the provider, metric, period, timezone and project scope first. Inspect import diagnostics and the last successful import. For a supported completed response, compare its raw metering fields with its normalized database row. Then compare the filtered repository aggregate, the UI, and the CSV for the same scope. If raw and stored differ, investigate the adapter or checkpoint. If stored and UI differ, investigate filters, aggregation, coverage, or formatting. Reproduce the discrepancy with synthetic data before committing a fix.

A useful read-only first check, from the owner’s development account:

```sh
sqlite3 -readonly "$HOME/Library/Application Support/Tokenly/usage.sqlite" \
  'SELECT provider_id, COUNT(*) AS responses, COUNT(DISTINCT session_id) AS sessions FROM usage_records GROUP BY provider_id;'
```

This checks presence and scale. It cannot establish whether a provider omitted metering. Clearing history is a user operation that pauses imports and deletes local usage/checkpoints/attribution. Routine verification can use an isolated synthetic database instead.

## 8. Milestones, open work and acceptance

| Milestone | State at handover | What the next developer must demonstrate |
| --- | --- | --- |
| 1–15 · product foundations | Native shell, menu bar, widgets, storage, four importers, quotas, projects, financial features, reports, settings and release tooling exist. Earlier tasks retain individual outstanding checks. | Use the individual entries in TASKS.md for historical acceptance. Signed clean-Mac behavior and live provider evidence have their own remaining gates. |
| 16 · recorded dashboard data | Complete. The redesigned dashboard and scoped exports were connected to recorded data. | Preserve agreement across Overview, chart modes, projects, models, sessions and CSVs when changing queries. |
| 17 · provider update resilience | Complete. Source diagnostics, last successful import, folder reselection and deduplicated replay are implemented. | Unknown formats must be diagnosable. Preserve skipped-record warnings across idle scans and deduplicate replay when a reader changes. |
| 18 · four-agent verification | Three agents and the mixed-agent project verified. Claude Code open. | Obtain a supported, metered main-session transcript under the user’s control. Reconcile IDs, input buckets, output, timestamps, session and workspace against a read-only snapshot. Reimport and verify stable counts. Keep only synthetic regression material in Git. |
| 19 · verified finances | Connections accessible again; daily comparisons, complete UTC day validation and Google credit breakdown implemented. Live acceptance open. | Compare each of the three providers with an authorized report over matching days, scope and currency. Exercise Google sign-in from the distributed build. Resolve the personal subscription onboarding decision separately. |
| 20 · signed private beta | Pending. | Install on clean Macs. Verify permissions, onboarding, upgrades, signed widgets, App Group data, alerts, launch at login and menu-bar-only refresh with the main window closed. Check history survives upgrade. |
| 21 · paid direct download | Pending. | Verify Developer ID distribution, notarized install, purchase, activation, signed updates and retained history end to end. Final commercial terms and delivery readiness are open. |

### Concrete resumption sequence for M19

1. Open **Finances → Billing connections → Connections**. Record which sources are configured. Unavailable and zero spending are distinct test cases.
2. For Google, provision Tokenly’s registered desktop OAuth client ID into the build. Use an authorized account with a readable existing standard BigQuery billing export. Verify browser consent, account discovery, export selection, and the result when no export is available. Repeat the sign-in on the signed distribution candidate.
3. For OpenAI, use a billing-authorized organization credential entered directly in Tokenly. For Claude Console, use an authorized admin sign-in or billing key. Confirm account scope and UTC reporting boundaries before comparing values.
4. Compare each completed day and the period total to the provider report in the original currency. For Google, compare charges, signed credits and net separately. For Claude, compare the before-credit amount in the same units. Exclude the current incomplete UTC day.
5. Record a pass or a specific blocker for each provider. If a discrepancy appears, add a sanitized regression test, fix the calculation at its source, then repeat the live comparison. An empty report, a passing mock, and a matching real charge are three distinct results.

### Verification and delivery conventions

Data-layer tests cover parsing, duplicate identities, missing fields, checkpoint recovery, project corrections, reporting, currency separation, billing export discovery and invalid-report handling and OAuth callback validation where fixtures exist. The standalone app was rebuilt and all **58 tests passed** during preparation of this handover. Previous local checks exercised the redesigned window, scoped exports and opening the Connections sheet. A clean-machine install, signed widget gallery result or live billing match needs separate evidence.

For any milestone, verify through the normal app entry point, document what changed and what the user can now do, record the evidence and outstanding gaps, and update TASKS.md and PROGRESS.md. Push scoped completed commits to the private origin. The release script expects a signed export with matching app and widget entitlements and a notary keychain profile. Use the [release checklist](README.md) when those prerequisites are available.
