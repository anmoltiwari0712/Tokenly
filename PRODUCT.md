# Tokenly

- **Wordmark** `tokenly.`
- **Tagline** Know what you burn.
- **Headline** Your Mac has a battery indicator. Now your AI does too.

Tokenly helps developers, indie hackers, and AI coding tool users understand AI usage across coding assistants, subscriptions, and API providers. The target platform is macOS 14 Sonoma and later. The [roadmap](TASKS.md) tracks feature availability.

## Standalone app

The resizable SwiftUI application launches through Applications, Spotlight, Launchpad, and the Dock. Its native sidebar offers these sections.

| Section | Requirements |
| --- | --- |
| Overview | Today, weekly, monthly, and all-time token totals. Active provider and project counts. Estimated API-equivalent value, actual API expenditure, credits, top model, and top project. Interactive Swift Charts and date-range filtering. |
| Providers | Connections, subscription plans, allowance windows, remaining usage, reset times, usage history, connection status, and freshness. |
| Projects | Associate sessions with explicit workspace metadata, repository paths, and Git data. Support manual merge, rename, and correction. Provide disjoint input buckets, output and reasoning, sessions, model requests, agent activity, provider and model splits, daily through monthly usage, costs, cache utilization, heatmaps, and session details. A project name in a conversation is insufficient evidence for attribution. |
| Activity | Search and sort session-level usage reports. |
| Models | Per-model consumption and historical comparisons. |
| Finances | Track plan expenditure, renewals, and quota utilization. Compare subscription prices with estimated API usage value. Track timestamped API balances, credits, caps, and spending. Show estimated usage value by project and keep actual charges and subscription payments distinct. |
| Insights | Derive trends, expensive sessions, cache utilization, project usage, and approaching quota exhaustion deterministically. |
| Reports | Daily, weekly, monthly, and custom ranges with CSV, JSON, and printable PDF exports. |
| Widgets | Help users configure and install native desktop widgets. |
| Settings | Manage providers, folder access, notifications, launch at login, privacy, data deletion, and diagnostics. |

Use SF Pro, monospaced numbers, SF Symbols, native toolbars, contextual menus, subtle animations, and macOS materials where appropriate. The design should resize comfortably, respond to system appearance, and stay compact and accessible. The dark palette uses a charcoal canvas (`#101112`), neutral surfaces (`#181A1B`, `#202322`), and a lime accent (`#B7F58B`). Each agent has a consistent color and symbol. Overview shows compact international counts by default and offers Indian formatting in Settings. Apple Activity Monitor, Screen Time, Raycast, Linear, and iStat Menus inform the design while Tokenly retains its own visual identity.

## Menu bar

Tokenly keeps monitoring when the main window is closed. The indicator can show an icon, a selected provider percentage, multiple percentages, an exhausted provider count, or compact quota indicators. The popover shows provider names and icons, remaining allowance, a progress bar, relevant window, exhaustion state, reset countdown, and update time. It lists upcoming resets and offers refresh, dashboard, provider details, settings, and quit actions. Use green, amber, red, and gray for healthy, approaching exhaustion, exhausted, and unavailable states respectively, paired with text or symbols. Detailed analysis lives in the standalone app.

## Desktop and Notification Center widgets

Users add Tokenly through the native macOS widget gallery. Use WidgetKit and App Intents, show freshness, and deep-link to the relevant app section.

| Widget | Content |
| --- | --- |
| Small single provider | Name, remaining quota, progress, and reset countdown. |
| Medium multi-provider | Up to four selected providers with remaining quota, progress, and reset details. |
| Large usage overview | Provider allowances, today's tokens, weekly usage, top project, and estimated API-equivalent value. |
| Project tracker | Selected project, recorded tokens, weekly activity, and estimated API-equivalent value. |
| Upcoming resets | Exhausted providers, pending resets, and countdowns. |
| API credits | Promotional credits, prepaid balance, recorded spending, and available spending cap. |

## Providers and data

Initial priorities are OpenAI Codex, Claude Code, Google Antigravity, and Gemini CLI. Future candidates include Cursor, ChatGPT, Gemini, GitHub Copilot, Cline, OpenRouter, and API billing providers. Support depends on validated provider capabilities. Show unavailable metrics explicitly and never derive exact remaining tokens from quota percentages.

Use official APIs, supported exports, and permitted local data such as SQLite, JSON, and JSONL. Keep provider files read-only. Validate source schemas, request identity, and token accounting before presenting data. Treat authentication bypass, cookie extraction, invented endpoints, quota manipulation, and automated account rotation as out of scope. Surface discovered, parsed, skipped, duplicate, and unsupported record counts. See [ARCHITECTURE.md](ARCHITECTURE.md) for the data contract.

## Privacy and performance

Core features work locally with no required account, cloud service, or paid AI API. Keep conversations and source code on-device, avoid hidden telemetry and unnecessary network requests, and request only necessary folder permissions. Use Keychain for any future secrets and offer deletion controls for stored usage metadata. Keep idle CPU, memory, and battery usage low. Historical imports run asynchronously with progress and cancellation.
