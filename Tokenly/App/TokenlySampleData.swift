import Foundation

enum TokenlySampleData {
    static let daily7dSeries: [DailyAgentPoint] = [
        DailyAgentPoint(dayShort: "Fri", dateLabel: "20 Nov", codexM: 0, antigravityM: 4.07, claudeCodeM: 0, geminiCliM: 0, totalM: 4.07, estCostUsd: 0.48, responses: 28),
        DailyAgentPoint(dayShort: "Sat", dateLabel: "21 Nov", codexM: 0, antigravityM: 116.28, claudeCodeM: 0, geminiCliM: 0, totalM: 116.28, estCostUsd: 13.84, responses: 742),
        DailyAgentPoint(dayShort: "Sun", dateLabel: "22 Nov", codexM: 0, antigravityM: 135.79, claudeCodeM: 0, geminiCliM: 0, totalM: 135.79, estCostUsd: 15.92, responses: 896),
        DailyAgentPoint(dayShort: "Mon", dateLabel: "23 Nov", codexM: 0, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 0, estCostUsd: 0, responses: 0),
        DailyAgentPoint(dayShort: "Tue", dateLabel: "24 Nov", codexM: 0, antigravityM: 20.2, claudeCodeM: 0, geminiCliM: 0, totalM: 20.2, estCostUsd: 2.71, responses: 202),
        DailyAgentPoint(dayShort: "Wed", dateLabel: "25 Nov", codexM: 4.12, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 4.12, estCostUsd: 0.81, responses: 24),
        DailyAgentPoint(dayShort: "Thu", dateLabel: "26 Nov", codexM: 262.31, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 262.31, estCostUsd: 51.14, responses: 1255)
    ]

    static let todaySeries: [DailyAgentPoint] = [
        DailyAgentPoint(dayShort: "00:00", dateLabel: "12 AM", codexM: 0.06, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 0.06, estCostUsd: 0.02, responses: 5),
        DailyAgentPoint(dayShort: "03:00", dateLabel: "3 AM", codexM: 0, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 0, estCostUsd: 0, responses: 0),
        DailyAgentPoint(dayShort: "06:00", dateLabel: "6 AM", codexM: 12.4, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 12.4, estCostUsd: 2.42, responses: 68),
        DailyAgentPoint(dayShort: "08:00", dateLabel: "8 AM", codexM: 48.2, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 48.2, estCostUsd: 9.40, responses: 240),
        DailyAgentPoint(dayShort: "09:00", dateLabel: "9 AM", codexM: 86.15, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 86.15, estCostUsd: 16.82, responses: 412),
        DailyAgentPoint(dayShort: "10:00", dateLabel: "10 AM", codexM: 74.9, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 74.9, estCostUsd: 14.58, responses: 356),
        DailyAgentPoint(dayShort: "11:00", dateLabel: "11 AM", codexM: 40.6, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 40.6, estCostUsd: 7.90, responses: 174)
    ]

    static let monthly30dSeries: [DailyAgentPoint] = [
        DailyAgentPoint(dayShort: "Oct 30", dateLabel: "30 Oct", codexM: 0, antigravityM: 14.2, claudeCodeM: 0, geminiCliM: 0, totalM: 14.2, estCostUsd: 1.64, responses: 92),
        DailyAgentPoint(dayShort: "Nov 3", dateLabel: "3 Nov", codexM: 0, antigravityM: 28.4, claudeCodeM: 0, geminiCliM: 0, totalM: 28.4, estCostUsd: 3.18, responses: 184),
        DailyAgentPoint(dayShort: "Nov 7", dateLabel: "7 Nov", codexM: 0, antigravityM: 19.6, claudeCodeM: 0, geminiCliM: 0, totalM: 19.6, estCostUsd: 2.24, responses: 122),
        DailyAgentPoint(dayShort: "Nov 11", dateLabel: "11 Nov", codexM: 0, antigravityM: 34.8, claudeCodeM: 0, geminiCliM: 0, totalM: 34.8, estCostUsd: 4.12, responses: 215),
        DailyAgentPoint(dayShort: "Nov 15", dateLabel: "15 Nov", codexM: 0, antigravityM: 13.0, claudeCodeM: 0, geminiCliM: 0, totalM: 13.0, estCostUsd: 1.83, responses: 88),
        DailyAgentPoint(dayShort: "Nov 19", dateLabel: "19 Nov", codexM: 0, antigravityM: 123.18, claudeCodeM: 0, geminiCliM: 0, totalM: 123.18, estCostUsd: 14.36, responses: 740),
        DailyAgentPoint(dayShort: "Nov 21", dateLabel: "21 Nov", codexM: 0, antigravityM: 120.35, claudeCodeM: 0, geminiCliM: 0, totalM: 120.35, estCostUsd: 14.32, responses: 770),
        DailyAgentPoint(dayShort: "Nov 22", dateLabel: "22 Nov", codexM: 0, antigravityM: 135.79, claudeCodeM: 0, geminiCliM: 0, totalM: 135.79, estCostUsd: 15.92, responses: 896),
        DailyAgentPoint(dayShort: "Nov 24", dateLabel: "24 Nov", codexM: 0, antigravityM: 20.2, claudeCodeM: 0, geminiCliM: 0, totalM: 20.2, estCostUsd: 2.71, responses: 202),
        DailyAgentPoint(dayShort: "Nov 26", dateLabel: "26 Nov", codexM: 266.43, antigravityM: 0, claudeCodeM: 0, geminiCliM: 0, totalM: 266.43, estCostUsd: 51.94, responses: 1279)
    ]

    static let allTimeSeries: [DailyAgentPoint] = [
        DailyAgentPoint(dayShort: "May", dateLabel: "May 2026", codexM: 0, antigravityM: 0, claudeCodeM: 0, geminiCliM: 2.54, totalM: 2.54, estCostUsd: 0.64, responses: 24),
        DailyAgentPoint(dayShort: "Jun", dateLabel: "Jun 2026", codexM: 0, antigravityM: 18.4, claudeCodeM: 0, geminiCliM: 0, totalM: 18.4, estCostUsd: 2.10, responses: 112),
        DailyAgentPoint(dayShort: "Jul", dateLabel: "Jul 2026", codexM: 0, antigravityM: 42.1, claudeCodeM: 0, geminiCliM: 0, totalM: 42.1, estCostUsd: 4.95, responses: 268),
        DailyAgentPoint(dayShort: "Aug", dateLabel: "Aug 2026", codexM: 0, antigravityM: 31.2, claudeCodeM: 0, geminiCliM: 0, totalM: 31.2, estCostUsd: 3.68, responses: 196),
        DailyAgentPoint(dayShort: "Sep", dateLabel: "Sep 2026", codexM: 0, antigravityM: 58.6, claudeCodeM: 0, geminiCliM: 0, totalM: 58.6, estCostUsd: 6.94, responses: 350),
        DailyAgentPoint(dayShort: "Oct", dateLabel: "Oct 2026", codexM: 0, antigravityM: 112.4, claudeCodeM: 0, geminiCliM: 0, totalM: 112.4, estCostUsd: 13.25, responses: 685),
        DailyAgentPoint(dayShort: "Nov", dateLabel: "Nov 2026", codexM: 266.43, antigravityM: 404.21, claudeCodeM: 0, geminiCliM: 0, totalM: 670.64, estCostUsd: 98.42, responses: 4106)
    ]

    static let providers: [ProviderStatus] = [
        ProviderStatus(
            id: .codex,
            name: "Codex",
            status: .healthy,
            observedAt: "Observed 26 Nov 2026 at 11:25 AM",
            primaryWindow: ProviderQuotaWindow(
                id: "codex-weekly",
                label: "Weekly window",
                remainingPct: 99,
                consumedPct: 1,
                resetLabel: "Resets next week · 3 Dec 2026 at 11:02 AM",
                countdownSeconds: nil
            ),
            otherWindows: [],
            lifetimeTokensM: 266.43,
            setupHint: nil,
            setupActionLabel: nil,
            setupCommand: nil,
            statusNote: nil
        ),
        ProviderStatus(
            id: .antigravity,
            name: "Antigravity",
            status: .healthy,
            observedAt: "Observed 26 Nov 2026 at 11:25 AM",
            primaryWindow: ProviderQuotaWindow(
                id: "ag-claude-gpt-weekly",
                label: "Claude and GPT models · Weekly window",
                remainingPct: 48.9,
                consumedPct: 51.1,
                resetLabel: "Resets in 5 days · 1 Dec 2026 at 11:33 PM",
                countdownSeconds: nil
            ),
            otherWindows: [
                ProviderQuotaWindow(
                    id: "ag-gemini-5h",
                    label: "Gemini Models · 5-hour window",
                    remainingPct: 84.2,
                    consumedPct: 15.8,
                    resetLabel: "Resets in 4:56:54",
                    countdownSeconds: 4 * 3600 + 56 * 60 + 54
                ),
                ProviderQuotaWindow(
                    id: "ag-claude-5h",
                    label: "Claude and GPT models · 5-hour window",
                    remainingPct: 62.5,
                    consumedPct: 37.5,
                    resetLabel: "Resets in 4:56:54",
                    countdownSeconds: 4 * 3600 + 56 * 60 + 54
                ),
                ProviderQuotaWindow(
                    id: "ag-gemini-weekly",
                    label: "Gemini Models · Weekly window",
                    remainingPct: 73.4,
                    consumedPct: 26.6,
                    resetLabel: "1 Dec 2026 at 11:31 PM",
                    countdownSeconds: nil
                )
            ],
            lifetimeTokensM: 666.91,
            setupHint: nil,
            setupActionLabel: nil,
            setupCommand: nil,
            statusNote: "Quota synced from model picker"
        ),
        ProviderStatus(
            id: .claudeCode,
            name: "Claude Code",
            status: .unconfigured,
            observedAt: nil,
            primaryWindow: nil,
            otherWindows: [],
            lifetimeTokensM: 0,
            setupHint: "Waiting for quota from a Claude Code status line",
            setupActionLabel: "Copy Claude Code setup",
            setupCommand: #"claude config set --global statusLine.command "tokenly-bridge --agent claude-code --stdin""#,
            statusNote: nil
        ),
        ProviderStatus(
            id: .geminiCli,
            name: "Gemini CLI",
            status: .cliCheck,
            observedAt: nil,
            primaryWindow: nil,
            otherWindows: [],
            lifetimeTokensM: 2.54,
            setupHint: "Check supported account limits with /stats model",
            setupActionLabel: "Copy /stats command",
            setupCommand: #"gemini --non-interactive "/stats model""#,
            statusNote: nil
        )
    ]

    static let upcomingResets: [UpcomingResetItem] = [
        UpcomingResetItem(id: "rst-1", agentId: .antigravity, agentName: "Antigravity", windowLabel: "Gemini Models · 5-hour window", resetText: "4:56:54", countdownSeconds: 4 * 3600 + 56 * 60 + 54),
        UpcomingResetItem(id: "rst-2", agentId: .antigravity, agentName: "Antigravity", windowLabel: "Claude and GPT models · 5-hour window", resetText: "4:56:54", countdownSeconds: 4 * 3600 + 56 * 60 + 54),
        UpcomingResetItem(id: "rst-3", agentId: .antigravity, agentName: "Antigravity", windowLabel: "Gemini Models · Weekly window", resetText: "1 Dec 2026 at 11:31 PM", countdownSeconds: nil),
        UpcomingResetItem(id: "rst-4", agentId: .antigravity, agentName: "Antigravity", windowLabel: "Claude and GPT models · Weekly window", resetText: "1 Dec 2026 at 11:33 PM", countdownSeconds: nil),
        UpcomingResetItem(id: "rst-5", agentId: .codex, agentName: "Codex", windowLabel: "Weekly window", resetText: "3 Dec 2026 at 11:02 AM", countdownSeconds: nil)
    ]

    static let projects: [ProjectEntry] = [
        ProjectEntry(id: "proj-tokenly", name: "Tokenly", agentId: .codex, lastActive: "26 Nov 2026", recordedTokensM: 266.43, inputTokensM: 265.82, outputTokensK: 615.12, estApiValueUsd: 51.9443, isPartialValue: true, recent7dTokensM: 266.43, sparkBars: [0, 0, 0, 0, 0, 6, 100]),
        ProjectEntry(id: "proj-crossfade", name: "CrossFade", agentId: .antigravity, lastActive: "22 Nov 2026", recordedTokensM: 49.0, inputTokensM: 48.49, outputTokensK: 507.84, estApiValueUsd: 1.7768, isPartialValue: true, recent7dTokensM: 13.72, sparkBars: [12, 95, 0, 0, 14, 42, 0]),
        ProjectEntry(id: "proj-bilkuanmol", name: "bilkuanmol.live", agentId: .antigravity, lastActive: "22 Nov 2026", recordedTokensM: 35.02, inputTokensM: 34.94, outputTokensK: 88.04, estApiValueUsd: 0.9248, isPartialValue: true, recent7dTokensM: 8.86, sparkBars: [88, 62, 10, 0, 0, 74, 0]),
        ProjectEntry(id: "proj-auto-apply", name: "Auto Apply", agentId: .antigravity, lastActive: "19 Nov 2026", recordedTokensM: 123.18, inputTokensM: 122.67, outputTokensK: 513.67, estApiValueUsd: 14.355, isPartialValue: false, recent7dTokensM: 0, sparkBars: [100, 18, 12, 8, 4, 0, 0]),
        ProjectEntry(id: "proj-macy", name: "Macy", agentId: .antigravity, lastActive: "15 Nov 2026", recordedTokensM: 10.24, inputTokensM: 10.15, outputTokensK: 88.92, estApiValueUsd: 1.3401, isPartialValue: false, recent7dTokensM: 0, sparkBars: [45, 70, 22, 0, 0, 0, 0]),
        ProjectEntry(id: "proj-notch", name: "Notch", agentId: .antigravity, lastActive: "15 Nov 2026", recordedTokensM: 2.76, inputTokensM: 2.74, outputTokensK: 17.41, estApiValueUsd: 0.4898, isPartialValue: false, recent7dTokensM: 0, sparkBars: [30, 50, 15, 0, 0, 0, 0]),
        ProjectEntry(id: "proj-portfolio", name: "Portfolio", agentId: .antigravity, lastActive: "10 Nov 2026", recordedTokensM: nil, inputTokensM: nil, outputTokensK: nil, estApiValueUsd: nil, isPartialValue: false, recent7dTokensM: 0, sparkBars: []),
        ProjectEntry(id: "proj-bolt-app", name: "bolt-App", agentId: .antigravity, lastActive: "11 Sep 2026", recordedTokensM: nil, inputTokensM: nil, outputTokensK: nil, estApiValueUsd: nil, isPartialValue: false, recent7dTokensM: 0, sparkBars: []),
        ProjectEntry(id: "proj-hirs", name: "HIRS_PREVIEW", agentId: .antigravity, lastActive: "18 Aug 2026", recordedTokensM: nil, inputTokensM: nil, outputTokensK: nil, estApiValueUsd: nil, isPartialValue: false, recent7dTokensM: 0, sparkBars: []),
        ProjectEntry(id: "proj-jobify", name: "Jobify", agentId: .antigravity, lastActive: "5 Aug 2026", recordedTokensM: nil, inputTokensM: nil, outputTokensK: nil, estApiValueUsd: nil, isPartialValue: false, recent7dTokensM: 0, sparkBars: []),
        ProjectEntry(id: "proj-career-ops", name: "Career-Ops(OpenSource)", agentId: .geminiCli, lastActive: "17 May 2026", recordedTokensM: 2.54, inputTokensM: 2.52, outputTokensK: 20.7, estApiValueUsd: 0.6433, isPartialValue: false, recent7dTokensM: 0, sparkBars: [25, 64, 18, 0, 0, 0, 0])
    ]

    static let sessions: [SessionEntry] = [
        SessionEntry(id: "s-1", project: "Tokenly", agentId: .codex, model: "GPT 6.2 Astra, GPT 6.2 Sol", dayShort: "Thu", lastActive: "26 Nov at 11:04 AM", tokensM: 266.37, responses: 1274, estApiValueUsd: 51.9443, isPartialValue: true, cacheSharePct: 98.6, avgTokensPerResponseK: 209.1),
        SessionEntry(id: "s-2", project: "Tokenly", agentId: .codex, model: "Codex Auto Review", dayShort: "Thu", lastActive: "26 Nov at 12:01 AM", tokensM: 0.06334, responses: 5, estApiValueUsd: nil, isPartialValue: false, cacheSharePct: 73.5, avgTokensPerResponseK: 12.7),
        SessionEntry(id: "s-3", project: "Unassigned", agentId: .antigravity, model: "Claude Opus 4 6 Thinking, Gemini 3.8 Flash Medium", dayShort: "Tue", lastActive: "24 Nov at 11:39 PM", tokensM: 253.57, responses: 1716, estApiValueUsd: 30.1602, isPartialValue: false, cacheSharePct: 96.7, avgTokensPerResponseK: 147.8),
        SessionEntry(id: "s-4", project: "Unassigned", agentId: .antigravity, model: "Gemini 3.8 Flash Medium", dayShort: "Tue", lastActive: "24 Nov at 5:47 PM", tokensM: 0.03836, responses: 3, estApiValueUsd: 0.0191, isPartialValue: false, cacheSharePct: 84.2, avgTokensPerResponseK: 12.8),
        SessionEntry(id: "s-5", project: "CrossFade", agentId: .antigravity, model: "Gemini 3.8 Flash Medium", dayShort: "Sun", lastActive: "22 Nov at 6:09 PM", tokensM: 13.72, responses: 100, estApiValueUsd: 1.7768, isPartialValue: true, cacheSharePct: 96.4, avgTokensPerResponseK: 137.2),
        SessionEntry(id: "s-6", project: "bilkuanmol.live", agentId: .antigravity, model: "Gemini 3.8 Flash High", dayShort: "Sun", lastActive: "22 Nov at 5:59 PM", tokensM: 8.86, responses: 37, estApiValueUsd: 0.9248, isPartialValue: false, cacheSharePct: 96.5, avgTokensPerResponseK: 239.5),
        SessionEntry(id: "s-7", project: "Unassigned", agentId: .antigravity, model: "Gemini 3.8 Flash Medium", dayShort: "Sun", lastActive: "22 Nov at 1:52 PM", tokensM: 0.03841, responses: 3, estApiValueUsd: 0.0188, isPartialValue: false, cacheSharePct: 86.0, avgTokensPerResponseK: 12.8),
        SessionEntry(id: "s-8", project: "Unassigned", agentId: .antigravity, model: "Gemini 3.8 Flash Medium", dayShort: "Sat", lastActive: "21 Nov at 11:41 PM", tokensM: 0.07891, responses: 6, estApiValueUsd: 0.0359, isPartialValue: false, cacheSharePct: 88.1, avgTokensPerResponseK: 13.2),
        SessionEntry(id: "s-9", project: "Unassigned", agentId: .antigravity, model: "Gemini 3.8 Flash Medium", dayShort: "Sat", lastActive: "21 Nov at 7:29 PM", tokensM: 0.03902, responses: 3, estApiValueUsd: 0.0202, isPartialValue: false, cacheSharePct: 84.5, avgTokensPerResponseK: 13.0)
    ]

    static let models: [ModelUsageEntry] = [
        ModelUsageEntry(id: "m-1", model: "Gemini 3.8 Flash Medium", agentId: .antigravity, tokensM: 265.99, sharePct: 49.0, responses: 1804, cachedInputPct: 96.8, estApiValueUsd: 29.994),
        ModelUsageEntry(id: "m-2", model: "GPT 6.2 Sol", agentId: .codex, tokensM: 239.43, sharePct: 44.1, responses: 1103, cachedInputPct: 98.7, estApiValueUsd: 35.0252),
        ModelUsageEntry(id: "m-3", model: "GPT 6.2 Astra", agentId: .codex, tokensM: 26.65, sharePct: 4.9, responses: 170, cachedInputPct: 98.2, estApiValueUsd: 16.9191),
        ModelUsageEntry(id: "m-4", model: "Gemini 3.8 Flash High", agentId: .antigravity, tokensM: 8.86, sharePct: 1.6, responses: 37, cachedInputPct: 96.5, estApiValueUsd: 0.9248),
        ModelUsageEntry(id: "m-5", model: "Claude Opus 4 6 Thinking", agentId: .antigravity, tokensM: 1.10, sharePct: 0.2, responses: 11, cachedInputPct: 79.0, estApiValueUsd: 2.0369),
        ModelUsageEntry(id: "m-6", model: "GPT Oss 120b Medium", agentId: .antigravity, tokensM: 0.3947, sharePct: 0.1, responses: 16, cachedInputPct: 81.8, estApiValueUsd: nil),
        ModelUsageEntry(id: "m-7", model: "Unknown model", agentId: .codex, tokensM: 0.29716, sharePct: 0.05, responses: 1, cachedInputPct: 99.8, estApiValueUsd: nil),
        ModelUsageEntry(id: "m-8", model: "Codex Auto Review", agentId: .codex, tokensM: 0.06334, sharePct: 0.01, responses: 5, cachedInputPct: 73.5, estApiValueUsd: nil)
    ]

    static func series(for range: TokenlyRange) -> [DailyAgentPoint] {
        switch range {
        case .today: return todaySeries
        case .sevenDays: return daily7dSeries
        case .thirtyDays: return monthly30dSeries
        case .all: return allTimeSeries
        }
    }
}
