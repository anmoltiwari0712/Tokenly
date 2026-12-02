# Milestone roadmap

Complete only the milestone assigned for the current session. Dependencies refer to milestone numbers.

## UI enhancement handoff

The TokenDock reference pass is the baseline for the next UI brief. See the [current handoff](PROGRESS.md#current-handoff) for the reference location and source map.

- Keep the assigned views native to macOS 14 and later. Preserve the existing sidebar routes, controls, and data-driven empty and unavailable states.
- Confirm that overview totals, chart marks, and drill-downs still agree under the same agent and date filters. Preserve live quota freshness and reset behavior, project attribution, and the distinction between estimated value and recorded charges.
- Open each edited page at wide and half-window widths. Check light and dark appearance, keyboard navigation, and meaningful accessibility labels. Exercise project and session drill-downs or provider setup links wherever the edited UI exposes them.
- [x] Match the window title-bar area to the workspace header in both appearances and keep the sidebar toggle accessible.
- Run `sh scripts/build-local.sh` and `swift test --disable-xctest --enable-swift-testing` on the Command Line Tools setup. Use the existing [signed build instructions](README.md#native-widgets) for widget installation checks when signing is available.
- Update [PROGRESS.md](PROGRESS.md) with verified changes and any remaining checks. Commit scoped changes and push them to the private origin.

## 1. Project Foundation

**Objective** Establish Tokenly as a standalone native macOS application.

- [x] Inspect the workspace and tools, initialize Git, and create project documentation.
- [x] Create the Xcode app target and shared scheme.
- [x] Add shared usage models and the system-aware design palette.
- [x] Create a resizable window and native sidebar with placeholder navigation.
- [x] Build and verify launch.

- **Dependencies** macOS, a macOS SDK, and Swift.
- **Acceptance** Tokenly builds and launches as a standalone macOS application.
- **Sources** `Tokenly.xcodeproj`, `Tokenly/App`, `Tokenly/Design`, `Tokenly/Domain`, `scripts/build-local.sh`.
- **Blockers** Full Xcode is unavailable on the development Mac. The installed SDK and Command Line Tools provide the local bundle build.

## 2. Overview Dashboard

**Objective** Deliver a polished dashboard using isolated demo data.

- [x] Build Overview and reusable metric components.
- [x] Add Swift Charts and date-range filtering with visibly labeled demo data.
- [x] Use recorded provider buckets in Trend and Agent Split for tokens, responses, and estimated API value.
- [x] Verify light and dark appearance and resizing.

- **Dependencies** 1.
- **Acceptance** Chart and metrics respond to the date range and demo status is visible.
- **Sources** `Tokenly/App/MainWindowView.swift`, `Tokenly/Overview`, `Tokenly/Design/TokenlyPalette.swift`.
- **Blockers** None known.

## 3. Menu Bar

**Objective** Make quota monitoring available independently of the dashboard.

- [x] Add a native MenuBarExtra and provider quota popover.
- [x] Show exhausted and approaching-limit states and reset countdowns.
- [x] Route actions to the app and keep the app running when the window closes.
- [ ] Confirm the system status item opens its popover with the main window closed on macOS.

- **Dependencies** 1–2.
- **Acceptance** Menu bar monitoring is usable with the main window closed.
- **Sources** `Tokenly/App/TokenlyApp.swift`, `Tokenly/App/MainWindowView.swift`, `Tokenly/MenuBar`.
- **Blockers** The computer-control tool exposes application windows only on this Mac. Panel behavior and routing were checked in an isolated window. Live provider quotas arrive in milestone 8.

## 4. Native Widgets

**Objective** Make native Tokenly widgets available in the macOS gallery.

- [x] Add and embed a WidgetKit target, App Group entitlements, and shared snapshots.
- [x] Implement small, medium, and large widgets with App Intents provider selection.
- [x] Add freshness, reset transitions, and deep links.
- [ ] Verify the signed build in the macOS desktop widget gallery, including provider editing and App Group reads.

- **Dependencies** 1–3 and matching signing with App Group capability.
- **Acceptance** The small, medium, and large widgets can be added from the desktop widget gallery in a signed build.
- **Sources** `Tokenly.xcodeproj`, `Tokenly/Widgets`, `Tokenly/WidgetShared`, `Tokenly/App/WidgetSnapshotPublisher.swift`, and both entitlements files.
- **Blockers** This Mac has Command Line Tools and no valid signing identity. Gallery verification requires full Xcode and a team that can provision the same App Group on both targets.

## 5. Persistence and Data Engine

**Objective** Persist and query normalized usage with accurate aggregation.

- [x] Add SQLite storage, migrations, and repositories for normalized records.
- [x] Add incremental ingestion, request deduplication, and accounting tests.

- **Dependencies** 1 and Foundation usage models.
- **Acceptance** Records survive reopening and can be queried and aggregated accurately, including repeated imports.
- **Sources** `Tokenly/Domain/Usage.swift`, `Tokenly/Persistence`, and `Tests/TokenlyDataTests`.
- **Blockers** None known.

## 6. First Real Provider — Codex

**Objective** Display genuine Codex historical usage.

- [x] Identify permitted usage data and verify token semantics and request IDs.
- [x] Build the read-only collector with workspace attribution, tests, and diagnostics.
- [x] Connect persisted usage to Overview and import supported providers automatically while Tokenly runs.

- **Dependencies** 2 and 5.
- **Acceptance** Verified historical Codex data appears in the dashboard with accurate totals.
- **Sources** `Tokenly/Providers`, `Tokenly/Persistence`, `Tokenly/Overview/RecordedOverview.swift`, and `Tests/TokenlyDataTests/CodexImporterTests.swift`.
- **Blockers** None for the verified rollout format. Other CLI versions and session-total-only rollouts are skipped.

## 7. Second Provider — Claude Code

**Objective** Track Claude Code independently of Codex.

- [x] Investigate supported usage data and implement a read-only collector.
- [x] Validate accounting and independent provider analytics with synthetic transcripts.
- [ ] Smoke-test against saved Claude Code transcripts when available.

- **Dependencies** 5–6.
- **Acceptance** Codex and Claude Code usage remain attributable to the correct provider.
- **Sources** `Tokenly/Providers/ClaudeCodeImporter.swift`, the shared JSONL reader, `Tokenly/Overview/RecordedOverview.swift`, and `Tests/TokenlyDataTests/ClaudeCodeImporterTests.swift`.
- **Blockers** The installed Claude Code CLI has no saved local transcripts on this Mac. The app and fixture suite verify both providers’ separate totals.

## 8. Live Quota Monitoring

**Objective** Present genuine allowance and reset information.

- [x] Confirm the documented Codex App Server quota interface against the locally signed-in CLI.
- [x] Surface reported allowance windows, reset times, and stale states.
- [x] Connect quotas to the menu bar and widget snapshots and add opt-in notifications.
- [x] Identify the live quota feed on Providers and link each provider’s recorded history and quota guide.
- [x] Connect live Antigravity quotas and preserve the reported reset for each model-group window.
- [x] Add an opt-in Claude Code status-line capture and verify the supported fields with synthetic payloads.
- [ ] Verify Claude Code quota capture with a signed-in session that reports subscription windows.
- [ ] Verify WidgetKit and App Group delivery in a signed build.

- **Dependencies** 3–4 and the provider adapter from 6.
- **Acceptance** At least one supported provider supplies genuine quota data through Tokenly.
- **Sources** `Tokenly/Providers/CodexQuotaClient.swift`, `Tokenly/Providers/AntigravityQuotaClient.swift`, `Tokenly/Providers/ClaudeQuotaCapture.swift`, `Tokenly/Domain/QuotaSnapshot.swift`, `Tokenly/App/QuotaMonitor.swift`, the quota panel, and widget snapshots.
- **Blockers** Signed widget delivery requires full Xcode and an App Group signing identity. The Codex account returned one window. Claude Code is signed out on this Mac. Gemini CLI documents interactive `/stats model`, and the verified headless output carries session statistics.

## 9. Antigravity Integration

**Objective** Extract validated historical usage with transparent diagnostics.

- [x] Inspect the conversation database schemas and compare the documented local transcript with the parallel full export.
- [x] Validate metering fields and response identity against real transcripts. Document workspace coverage.
- [x] Exercise accounting, duplicates, file updates, and count-free transcripts with fixtures. Verify the app against real totals.

- **Dependencies** 5–6.
- **Acceptance** Display validated history and diagnostics, or document why reliable extraction is unavailable.
- **Sources** `Tokenly/Providers/AntigravityImporter.swift`, Overview, and `Tests/TokenlyDataTests/AntigravityImporterTests.swift`.
- **Known limits** Count-free IDE transcripts are excluded. The imported transcript fields provide no verified workspace attribution or separate reasoning and cache-write counts.

## 10. Gemini CLI

**Objective** Add verified Gemini CLI usage.

- [x] Verify the Gemini CLI JSONL session format and implement the read-only adapter.
- [x] Validate token accounting, replay deduplication, and workspace attribution with fixtures and a local session audit.

- **Dependencies** 5–6.
- **Acceptance** Verified Gemini CLI records appear with tested accounting and project attribution.
- **Sources** `Tokenly/Providers/GeminiCLIImporter.swift`, Overview, and `Tests/TokenlyDataTests/GeminiCLIImporterTests.swift`.
- **Known limits** Main-session JSONL is verified. Legacy JSON, nested subagent logs, provider quotas, and billing are outside this integration.

## 11. Project Analytics

**Objective** Show how usage is distributed across workspaces.

- [x] Implement project grouping, user corrections, and detail reports.
- [x] Add model and provider splits, heatmaps, and session details.
- [x] Add the project tracker widget.
- [x] Open Projects on a recent-first directory with input, output, provider names, and a project detail view.
- [x] Reconcile Antigravity workspace attribution with existing transcript counts by conversation ID.
- [x] Adapt the Projects and Providers layouts to full screen and refresh project usage and attribution automatically.
- [x] Show all recorded agents on each live project and provide an on-demand provider scan from the directory.
- [x] Match project details to the workspace design and make agent, management, and session correction menus reachable across their full controls.
- [ ] Verify project selection, reload, and deep linking in a signed WidgetKit build.

- **Dependencies** 4–6.
- **Acceptance** Corrected projects have distinct, consistent totals and session details across reports and widgets.
- **Sources** `Tokenly/App/ProjectsDashboard.swift`, `Tokenly/Persistence/SQLiteProjects.swift`, `Tokenly/Persistence/ProjectAnalytics.swift`, and `Tokenly/Widgets/ProjectTrackerWidget.swift`.
- **Blockers** The project widget compiles and uses the verified report aggregation. Displaying the installed widget requires full Xcode and a signing identity with the shared App Group.

## 12. Finances

**Status** On hold. Remaining work is in the backlog below.

**Objective** Explain AI spending and usage value accurately.

- [x] Add versioned pricing, API-equivalent calculations, and currency preferences.
- [x] Add manual subscription management, recorded charges, and saved OpenAI cost report import.
- [x] Consolidate Finances into one page with monthly and annual plan costs, subscription value, API billing snapshots, and project cost accounting.
- [x] Add optional OpenAI, Claude Console, and Google Cloud billing connections. Detect available plan and credit information from signed-in tools.
- [x] Add Keychain-backed Google and Claude Console browser sign-in.
- [x] Discover standard Google Cloud billing exports and show reported costs by billing account after sign-in.

**Backlog**

- [x] Organize Finances by plans, spending, estimated value, and account connections. Keep live billing verification in the backlog.
- [ ] Provision the developer-owned Google Desktop OAuth client and verify the complete sign-in, export discovery, and spending flow on a live account.
- [ ] Verify live OpenAI and Claude organization cost reports with authorized accounts. Revisit lower-friction imports for subscription invoices, renewals, and API wallets where live access is unavailable.

- **Dependencies** 5–7.
- **Acceptance** Actual API costs, subscription costs, and estimates are labeled separately with currency.
- **Sources** `Tokenly/Domain/Usage.swift`, `Tokenly/Domain/Pricing.swift`, `Tokenly/Persistence/BillingLedger.swift`, and `Tokenly/App/BillingDashboard.swift`.
- **Coverage** Live API spending requires an OpenAI organization Admin API key, authorized Claude Console admin sign-in or billing key, or a readable Google Cloud billing export table. After Google sign-in, Tokenly searches accessible projects linked to the billing accounts. Google account discovery works independently of table setup. Consumer subscription invoices and renewals and API wallets use provider portals or manual entry.

## 13. Reports and Insights

**Objective** Make historical usage interpretable and portable.

- [x] Add historical reports, comparisons, CSV and JSON exports, and printable reports.
- [x] Add deterministic usage insights.

- **Dependencies** 5–6 and 11. Reports use recorded request charges and pricing estimates from the local usage store.
- **Acceptance** Date-range exports agree with in-app totals and insights work locally.
- **Sources** `Tokenly/App/UsageReportsDashboard.swift`, `Tokenly/App/UsageReportPrinting.swift`, `Tokenly/Persistence/UsageReport.swift`, and `Tokenly/Persistence/UsageReportExport.swift`.
- **Blockers** None known.

## 14. Onboarding and Settings

**Objective** Let users connect sources and manage local behavior and data.

- [x] Add provider onboarding, folder permissions, and widget guidance.
- [x] Add notification and launch-at-login settings.
- [x] Add privacy controls, data deletion, and diagnostics.

- **Dependencies** 4, 6, and 8.
- **Acceptance** Users can grant or revoke needed access and control data, notifications, and launch behavior.
- **Sources** `Tokenly/App/SettingsDashboard.swift`, `Tokenly/App/ProviderAccess.swift`, `Tokenly/Overview/RecordedOverview.swift`, and `Tokenly/Persistence/SQLiteUsageRepository.swift`.
- **Verification** The standalone build and 50 tests passed. A local smoke check reopened a read-only bookmark and then verified that revoking access stops imports. Live system notification delivery and Login Items approval remain to be verified with a signed app.

## 15. Production Readiness

**Objective** Prepare a distributable release.

- [x] Audit local security, privacy, and accounting. Reuse SQLite polling resources and bound quota-cache reads.
- [x] Verify native Settings accessibility, keyboard shortcut, diagnostics, and destructive-action confirmation.
- [ ] Verify signed notification delivery, login registration and launch, menu-bar-only lifecycle, and installed widgets on a test Mac.
- [x] Create the app icon and document signing, notarization, and release steps. Add release packaging checks.
- [ ] Export, notarize, staple, and verify the signed distribution package.

- **Dependencies** 1–14 and release signing credentials.
- **Acceptance** Release checks pass and a signed distributable app is ready.
- **Sources** `Tokenly.xcodeproj`, future app and widget assets and tests, `README.md`.
- **Blockers** Full Xcode, a Developer ID Application identity, a provisioned or team-prefixed App Group, and notarization access are required for signed checks and packaging.


## Dashboard redesign

- [x] Present recorded usage across all four agents by default with interactive metric cards, a trend or bar chart, agent shares, and project drill-downs.
- [x] Make Activity and Models searchable. Carry the selected agent and period from Overview into the explorers and project details.
- [x] Apply shared native surfaces, type, and appearance controls across the dashboard. Add provider and project filters, period comparisons, finance sections, and a quota widget preview.
- [x] Reconcile drill-down totals in a synthetic regression test. Review navigation, keyboard search, light and dark appearance, and wide and narrow layouts on macOS.

## Premium macOS UI redesign

1. [x] Shared design system and application shell. Use semantic colors, compact numeric presentation, native window controls, and accessible sidebar selection.
2. Overview dashboard
   - [x] Preserve the approved header, input/output KPIs, trend footprint, and agent mix. Refine the lower project, composition, model, and value sections and the filter menus.
   - [x] Additional chart modes for simultaneous daily provider series, historical composition, and estimated API value. The approved four KPIs remain the baseline.
3. [x] Providers. Prioritize remaining allowance, configurable thresholds, expandable windows, and a chronological reset timeline.
4. [x] Projects and project details. Add grid and table presentations, recorded sparklines, and attribution tools.
5. [x] Activity and Models. Add sortable native tables, distribution summaries, and a session inspector.
6. [x] Finances, Insights and Reports. Apply the new visual hierarchy and distinguish observed costs from estimates.
7. [x] Menu bar and widgets. Adapt shared visual treatments to compact surfaces.
8. [x] Accessibility and final polish. Audit focus, contrast, resizing, chart descriptions, and appearance across all pages.

The standalone app and widget source checks cover the redesign. Installation and delivery tests for signed widgets remain in milestones 11 and 15.

## TokenDock reference pass

- [x] Adapt Overview, Providers, Projects, Activity, and Models to the supplied reference in native SwiftUI.
- [x] Verify chart controls, quota windows, project drill-downs, session filters, and model inspection with the existing local data.
- [x] Scope the new appearance to the five workspace pages and keep import, quota, billing, and storage code intact.

## Layout and motion audit

- [x] Equalize provider and project cards within each row and stack panels when the window narrows.
- [x] Keep sidebar, toolbar, filters, and table columns reachable at compact widths.
- [x] Animate progress fills, chart updates, and metric values with Reduce Motion support.
- [x] Include the revamped SwiftUI sources in the Xcode app target.
- [x] Reconnect sample-backed views and exports to recorded usage. Reconcile Overview, Activity, and Models and preserve unavailable quota readings.

## Paid release milestones

Retain the existing dashboard design. Use the UI acceptance checklist above for changes to data presentation.

| Milestone | Target | Exit criteria |
| --- | --- | --- |
| 16 · Recorded dashboard data | Complete | The live workspace, estimates, insights, and CSVs use recorded data. Unknown quotas show their status. Synthetic empty and populated stores reconcile across the ledger fields, filters, and views. |
| 17 · Provider update resilience | Complete | Identify supported sources, distinguish a moved or unreadable source from inactivity, expose last successful import and coverage, and exercise recovery and deduplicated replay after format changes. |
| 18 · Four-agent verification | 3 of 4 verified · awaiting a real Claude Code session | Reconcile real sessions for Codex, Antigravity, Claude Code, and Gemini CLI. Verify a two-agent project and publish the supported metrics per provider. |
| 19 · Local Subscription ROI & Billing Cleanup | Complete | Removed broken enterprise cloud/OAuth billing connectors; added local developer subscription presets, 30-day plan ROI multiple, manual API balances, and prompt cache savings. |
| 20 · Resilient Parsers, Keep-Awake & Focus Mode | Complete | Removed hardcoded upper-bound CLI version rejections, added signed manifest + prefix pricing + custom model rates, implemented Tier 1 `IOKit` agent Keep-Awake, and shipped Builder’s Focus Mode quota alerts. |
| 21 · Navigation Overhaul, Edge HUD, Notch & Desktop Widgets | Complete | Overhauled window top bar & Menu Bar Command HUD, shipped frosted Screen-Edge Meter pill & flyout, Notch / Dynamic Island HUD (`NotchHUDController`), unified Clove-style palette/hairlines, and 4 Floating Desktop Widgets. |
| 22 · Live Dev Server Ports & Keep-Awake Watchdog | Complete | Read-only localhost listening dev port detection (`DevPortInspector`, `lsof`) integrated into the Notch, Edge, and Menu Bar `Now` HUD cards (`Open` / `Stop`) + `DevPortTests` unit coverage. |
| 23 · Paid direct download (\$4.99 + 2-day trial) | Keychain trial, license UI & `.dmg` script complete; Developer ID notarization & live store keys pending launch | Added 48h Keychain trial, `LicenseController`, `LicenseEngineTests`, Settings activation card, and `scripts/package-dmg.sh` (ready for `CODESIGN_IDENTITY` & `NOTARY_PROFILE`). |
