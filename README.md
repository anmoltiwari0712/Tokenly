# Tokenly

**Know what you burn.** Native macOS AI usage analytics for developers. See the [product specification](PRODUCT.md) and [roadmap](TASKS.md).

New to the codebase? The [project handover](HANDOVER.md) explains the active app, provider accounting, verification evidence, and where to resume development.

## Build and run

Tokenly targets macOS 14 Sonoma and later. For the full app and widgets, use Xcode 16 or newer with the signing setup below. Open `Tokenly.xcodeproj`, choose the `Tokenly` scheme and **My Mac**, then press **⌘R**. With signing configured, the terminal build is also available.

```sh
xcodebuild -project Tokenly.xcodeproj -scheme Tokenly -destination 'platform=macOS' -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Tokenly.app
```

For standalone app development, the Command Line Tools build includes the main app and menu bar companion.

```sh
sh scripts/build-local.sh
open .build/local/Tokenly.app
```

Quit any running Tokenly instance before opening a rebuilt app. To install the local build, drag `Tokenly.app` into Applications. See [AGENTS.md](AGENTS.md) for development conventions and the [current handoff](PROGRESS.md#current-handoff) for the source map and latest verification.

## Native widgets

1. Select the same Apple development team for `Tokenly` and `TokenlyWidgets` in Xcode. Register an App Group with that team and set the project’s `TOKENLY_APP_GROUP` to its identifier. The default is `group.com.tokenly.app`. Set `TOKENLY_BUNDLE_ID` if your team uses a different app bundle ID. Both targets use that base ID and the same App Group setting. [Apple App Group setup](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)
2. Build and launch the signed `Tokenly` scheme. The app embeds `TokenlyWidgets.appex` in `Contents/PlugIns` and publishes quota snapshots when observations change.
3. Control-click the desktop, choose **Edit Widgets**, and search for **Tokenly**. Add **Provider Quota**, **Provider Quotas**, **Usage Overview**, or **Project Tracker**. Use **Edit Widget** to choose a provider or project.
4. Compare Project Tracker with the same project and **7 days** in Projects. Click the tracker to open that project. Click a quota widget to open Providers or the overview widget to open Overview.

## Provider support and privacy

The **Providers** page shows remaining allowance and reported reset times separately from historical token usage. **View usage** opens that provider’s all-time Overview. **Refresh live quotas** checks Codex and Antigravity on demand. They also refresh at launch, about every five minutes, and at reported reset boundaries between checks. Each reading expires after 15 minutes. The menu bar and widgets use the window with the lowest reported remaining percentage. **Options → Indicator** changes the gauge, and **Options → Quota alerts** enables macOS alerts when observed remaining allowance crosses 20% or reaches zero.

- **Codex** uses the existing sign-in from the installed Codex CLI or the CLI bundled with ChatGPT. [Codex App Server rate limits](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)
- **Antigravity** uses the existing sign-in through Antigravity CLI 1.1.11 or later in the supported 1.x series. Tokenly displays each reported model group and quota window. [Antigravity CLI changelog](https://antigravity.google/docs/changelog?tab=cli)
- **Claude Code** supplies quota through the status line during an eligible signed-in session after a response. On **Providers**, use **Copy Claude Code setup** and merge the copied `statusLine` entry into your Claude Code settings. If you already use a status-line command, pass a copy of its JSON input to the copied Tokenly command and keep the existing command’s output. Tokenly checks for new observations about every 10 seconds. [Claude Code status line](https://code.claude.com/docs/en/statusline#rate-limit-usage)
- **Gemini CLI** documents `/stats model` for supported accounts. Tokenly imports local history, and its Providers page links to the interactive quota command. [Gemini CLI quota and pricing](https://geminicli.com/docs/resources/quota-and-pricing/#check-usage-and-limits)

Tokenly checks local Codex, Claude Code, Antigravity, and Gemini CLI usage at launch and about every 30 seconds while the app is running. The **Usage source** and **Date range** filters update Overview immediately. The selected provider’s import details below the chart show the last check, new responses, duplicates, and skipped records.

- **Codex** reads OpenAI `token_usage_record` rollouts from the `0.171.0` line in `sessions` and `archived_sessions` under `~/.codex` or an absolute `CODEX_HOME` supplied to Tokenly.
- **Claude Code** reads main-session `projects/<project>/<session>.jsonl` transcripts under `~/.claude` or an absolute `CLAUDE_CONFIG_DIR` supplied to Tokenly. The importer accepts the finalized usage fields from the Claude Code `2.1` line starting at `2.1.97`. [Claude Code transcript locations](https://code.claude.com/docs/en/claude-directory), [Claude Code 2.1.97 changelog](https://code.claude.com/docs/en/changelog#2-1-97)

- **Antigravity** reads the App and IDE conversation transcripts with recorded token fields. Overview includes reported fresh input, cache reads, and output from completed model responses. Transcripts without token fields are flagged in import details. Separate reasoning and cache writes are unavailable. Tokenly attributes a conversation to a project when the local conversation index identifies one workspace. [Antigravity transcript locations](https://antigravity.google/docs/hooks)
- **Gemini CLI** reads supported main-session `session-*.jsonl` logs from the `gemini` tool. The importer validates cached input, tool prompt tokens, output, and reasoning against the recorded response total. It assigns a workspace when the project marker matches the session. [Gemini CLI session management](https://geminicli.com/docs/cli/session-management/)

Use **Usage source** to select **Codex**, **Claude Code**, **Antigravity**, **Gemini CLI**, or **Demo**. Recorded totals reflect the supported local responses imported for that provider. Recorded API charges and credits depend on the available billing data. Demo includes labeled sample usage, spending, estimates, and credits. Tokenly stores imported usage metadata locally.

### Supported historical metrics

| Agent | Fresh input | Cached input | Cache writes | Output | Separate reasoning |
| --- | --- | --- | --- | --- | --- |
| Codex | Input less cache reads and writes | Reported | Reported | Includes reasoning | Reported |
| Antigravity | Reported | Reported | Unavailable | Reported | Unavailable |
| Gemini CLI | Input less cache reads, plus tool prompt tokens | Reported | Unavailable | Candidates plus thinking | When reported |
| Claude Code | Reported | When reported | When reported | Reported | Unavailable |

Each row describes supported metered responses. Reasoning is already included in normalized output. Missing counts can make totals partial. Historical token records alone cannot establish the amount billed.

## Project analytics

Open **Projects** for a recent-first list with all-time input and output totals and the tools used for each project. Input includes the reported fresh, cached, and cache-creation buckets. Select a project to view its date filters, heatmap, provider and model splits, and sessions. **Unassigned** keeps recorded usage with no verified workspace visible. Projects with conversation history and no verified token counts show **Unavailable**.

The project list and open report update automatically when Tokenly imports new usage or workspace attribution. The local import runs at launch and about every 30 seconds while Tokenly is running.

The **Manage projects** menu can add a workspace folder, rename a project, merge projects, or restore a merged project. Open a session and use **Correct project** to choose its project or return to the provider’s recorded attribution. Corrections also update the active-project metrics in Overview and the weekly Project Tracker widget.

## Finances

**Billing connections** refresh every 15 minutes while Tokenly runs. OpenAI API spending uses an organization Admin API key or an imported Costs API report. Claude Console can open a browser sign-in using Anthropic’s `ant` CLI (`brew install anthropics/tap/ant`) and an organization admin account. It also accepts a Console Admin API key or a Claude Enterprise `read:analytics` key. Both live reports use the last 30 complete UTC billing days. Claude’s costs are shown before credits. Tokenly keeps credentials in macOS Keychain. [OpenAI Costs API](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) · [Claude Cost Analytics API](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api)

**Google Cloud** appears in **Finances → Billing connections**. Choose **Connect Google**, then sign in and grant read-only Cloud Billing and BigQuery access in the browser. Tokenly lists your accessible billing accounts and looks for an existing standard billing export in projects linked to those accounts. It displays net costs by account for complete UTC billing days, including signed credits, in the original currency. If it can’t read an export, it shows why spending is unavailable. Existing custom table connections remain supported. [Cloud Billing project list](https://docs.cloud.google.com/billing/docs/reference/rest/v1/billingAccounts.projects/list) · [Standard billing export schema](https://docs.cloud.google.com/billing/docs/how-to/export-data-bigquery-tables/standard-usage)

For a daily comparison, open **Finances → Billing connections**, choose the reporting period, and expand **Daily billing amounts (UTC)**. Match the organization or billing account and compare each currency separately. Standard Google Cloud exports show charges, signed credits, and their net total.

**Developer provisioning for Google sign-in**. Register a Desktop OAuth client for Tokenly in a Cloud project with the Cloud Billing and BigQuery APIs available. Configure test users or complete Google's production verification as applicable. Set the registered public client ID via the `TOKENLY_GOOGLE_OAUTH_CLIENT_ID` Xcode build setting or environment variable for `scripts/build-local.sh`. Unprovisioned builds display Google sign-in as unavailable. End users only sign in. Tokenly reads an existing export through GET requests and creates no query jobs or exports. Automatic reads cover up to 50,000 rows per standard export. Cloud account discovery and cost access depend on the Google account’s IAM permissions. [Google desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app) · [BigQuery table read API](https://docs.cloud.google.com/bigquery/docs/reference/rest/v2/tabledata/list)

Finances also reads account status from Codex and Claude Code and Antigravity AI credits from the signed-in Antigravity CLI. Subscription invoices and renewal dates are available through the provider’s billing portal. Manual balance entries cover fields such as prepaid wallet balance, promotional-credit expiration, and spending cap. [Codex App Server account API](https://learn.chatgpt.com/docs/app-server), [Antigravity CLI credits](https://antigravity.google/docs/cli/credits), [Claude subscription billing](https://support.claude.com/en/articles/8325618-paid-plan-billing-faqs)

**Finances** tracks monthly and annual plan costs, renewal dates, promotions, and reported quota utilization. Link a plan to a provider to compare its price with the estimated API value of usage over a trailing month or year. A value multiple requires one tracked plan for the provider and a matching currency. Project cost accounting lists recorded tokens and estimated API value by project, with date and provider filters and pricing coverage. The catalog uses the published standard text-token rates verified on 26 November 2026. [OpenAI pricing](https://developers.openai.com/api/docs/pricing), [Claude pricing](https://platform.claude.com/docs/en/about-claude/pricing), [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing)

**Record charge** adds actual API charges or subscription payments from your own records. **Import OpenAI cost report** accepts a saved, complete, unpaginated OpenAI organization Costs API JSON response. Importing replaces the prior report. The app shows organization report totals separately from manually recorded charges and request-level costs to avoid overlap. Report totals are calculated from complete date buckets. [OpenAI Costs API response format](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs)

**Add API balance** tracks promotional credits, prepaid balances, spending caps, auto-reload status, month-to-date spending, and credit expiration from a timestamped manual entry. The preferred currency defaults new entries and orders totals. Each amount retains its original currency. Billing records and balance snapshots are stored locally.

## Settings and widget setup

On first launch, Tokenly opens **Settings**. Use each provider’s **History** menu to select a folder, pause scans, restore the default folder, or revoke the selected folder. **Local import details** lists file and record counts. **Notifications and login** controls quota alerts and macOS Login Items. **Clear Local Usage History** removes Tokenly’s imported data and pauses scans until you resume. **Widgets** explains how to add and configure available widgets.

## Reports and Insights

Use **Reports** to select Today, 7 days, 30 days, or a custom date range and filter by provider. Compare recorded totals with the preceding period. Choose **Export** for CSV, JSON, or **Print or Save PDF**. CSV and JSON include total, day, and provider rows for both periods. Select a grouping before summing rows.

**Insights** shows trends, project usage, cache share, session value estimates, and current quota limits using local records. The 7- and 30-day insight presets use completed days.

## Data engine tests

The test suite uses temporary SQLite files and synthetic usage and quota fixtures. With full Xcode selected, run `swift test --disable-swift-testing`. With Xcode Command Line Tools, run the same cases through Swift Testing.

```sh
xcrun swift test --disable-xctest --enable-swift-testing
```

## Distribution

The Command Line Tools build is ad hoc signed and supports local development. For a releasable build, use full Xcode and a **Developer ID Application** signing identity.

1. Configure both Xcode targets for the same team and associated App Group. For Developer ID distribution on macOS, a team-prefixed App Group such as `TEAMID.com.tokenly.app` uses team-prefix validation. If you use a registered `group.*` identifier, provision it for both targets and verify both exported entitlements. Set `TOKENLY_APP_GROUP` to the selected identifier in both targets through the shared project setting. Keep the release bundle IDs stable across updates. [Apple App Group setup](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)
2. Choose the **Tokenly** scheme, then **Product → Archive**. In Organizer, use **Distribute App → Direct Distribution** for an Xcode-managed notarized export. For manual notarization, export with **Developer ID Application** signing and hardened runtime without uploading from Organizer. The Release configuration already enables hardened runtime for both targets. [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
3. For a manual export, store notary credentials in a local Keychain profile using `xcrun notarytool store-credentials Tokenly-Notary`. Then run the packaging script. It verifies the signatures and widget App Group, submits a copy, staples the ticket, checks Gatekeeper, and writes a versioned ZIP with a SHA-256 checksum in `.build/release`. [Apple notarytool workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

   ```sh
   sh scripts/package-release.sh /path/to/exported/Tokenly.app Tokenly-Notary
   ```

### Signed release checks

- Install the exported app in **Applications** on a test Mac. Open it through Finder with Gatekeeper enabled. Verify the icon and the app and widget signatures on both supported architectures before sharing the ZIP.
- In light and dark appearance, use keyboard navigation and VoiceOver in the sidebar, Settings, Reports, and the quota menu. Check a narrow window and full screen.
- Grant and revoke a fixture folder in Settings, verify the paused state survives relaunch, and clear only synthetic usage history. Confirm Reports and the Project Tracker reflect the cleared data. Re-enable the fixture folder and verify its import resumes.
- Enable and disable quota alerts and **Launch at login** on the test Mac. Verify system authorization, notification delivery, and actual launch after login.
- Close the main window. Verify the menu-bar gauge remains active and **Dashboard** reopens the window. Quit from the gauge and confirm the process stops.
- Add Provider Quota, Provider Quotas, and Project Tracker in the macOS widget gallery. Check the configured provider and project, stale or missing observations, snapshot refresh, and deep links with the main window closed.
- Keep OAuth client provisioning and live billing verification in the Finances backlog until verified. Never package real provider logs, billing exports, or signing material with the app ZIP.
