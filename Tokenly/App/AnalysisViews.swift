import SwiftUI
import Charts

// MARK: - Finances View

struct FinancesView: View {
    @Bindable var store: TokenlyStore
    @State private var monthlyPlanCost: Double = 60

    private let weeklyApiValue: Double = 84.9001

    private var projected30dApiValue: Double {
        weeklyApiValue * (30.0 / 7.0)
    }

    private var netSubscriptionSavings: Double {
        projected30dApiValue - monthlyPlanCost
    }

    private struct CumulativeCostPoint: Identifiable {
        let id: String
        let day: String
        let cumulativeUsd: Double
    }

    private var cumulativeCostData: [CumulativeCostPoint] {
        var running = 0.0
        return TokenlySampleData.daily7dSeries.map { pt in
            running += pt.estCostUsd
            return CumulativeCostPoint(id: pt.id, day: pt.dayShort, cumulativeUsd: (running * 100).rounded() / 100)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Finances & API-equivalent value")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text("Compare seat subscription spend against equivalent pay-per-token API pricing across priced responses")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            // 4-Column Financial KPI Strip
            TokenlyCardGrid(minimumColumnWidth: 190, maximumColumns: 4, spacing: 1) {
                financeKpi(
                    label: "7-Day API-Equivalent Value",
                    value: String(format: "$%.2f", weeklyApiValue),
                    accent: TokenlyPalette.textPrimary,
                    sub: "3,125 of 3,147 responses priced (partial)"
                )
                financeKpi(
                    label: "30-Day API Run-Rate",
                    value: String(format: "$%.2f", projected30dApiValue),
                    accent: TokenlyPalette.textPrimary,
                    sub: "At current 7-day pace ($12.13/day)"
                )
                financeKpi(
                    label: "Subscription Value Delta",
                    value: String(format: "+$%.2f", max(0, netSubscriptionSavings)),
                    accent: TokenlyPalette.green,
                    sub: "vs $\(Int(monthlyPlanCost))/mo combined seat cost"
                )
                financeKpi(
                    label: "Prompt Cache Cost Avoidance",
                    value: "97.7%",
                    accent: TokenlyPalette.textPrimary,
                    sub: "528.47M cached reads vs 12.45M fresh"
                )
            }
            .background(TokenlyPalette.divider)
            .tokenlySurface()

            // Cumulative Spend Chart + Seat Budget Benchmark
            TokenlyCardGrid(minimumColumnWidth: 310, spacing: 24, firstColumnShare: 0.6) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("7-Day Cumulative API-Equivalent Spend")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Dashed line shows your configured monthly subscription cost ($\(Int(monthlyPlanCost)))")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    Chart {
                        ForEach(cumulativeCostData) { pt in
                            AreaMark(
                                x: .value("Day", pt.day),
                                y: .value("Cumulative USD", pt.cumulativeUsd)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(TokenlyPalette.green.opacity(0.16))

                            LineMark(
                                x: .value("Day", pt.day),
                                y: .value("Cumulative USD", pt.cumulativeUsd)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .foregroundStyle(TokenlyPalette.green)
                        }

                        RuleMark(y: .value("Seat Cost", monthlyPlanCost))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                            .foregroundStyle(TokenlyPalette.red)
                            .annotation(position: .top, alignment: .leading) {
                                Text("Seat Cost ($\(Int(monthlyPlanCost)))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(TokenlyPalette.red)
                            }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { val in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                                .foregroundStyle(TokenlyPalette.divider)
                            AxisValueLabel {
                                if let num = val.as(Double.self) {
                                    Text("$\(Int(num))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(TokenlyPalette.textMuted)
                                }
                            }
                        }
                    }
                    .frame(height: 250)
                }
                .tokenlyCard(fillRow: true)
                .frame(maxWidth: .infinity)

                // Seat Budget Benchmark
                VStack(alignment: .leading, spacing: 16) {
                    Text("Seat Budget Benchmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)

                    Divider().overlay(TokenlyPalette.divider)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Combined Monthly Plans")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Spacer()
                            Text("$\(Int(monthlyPlanCost))/mo")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                        Slider(value: $monthlyPlanCost, in: 20...250, step: 10)
                            .tint(TokenlyPalette.green)
                    }

                    VStack(spacing: 0) {
                        ForEach(store.models.filter { $0.estApiValueUsd != nil }) { model in
                            HStack {
                                Text(model.model)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(TokenlyPalette.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(String(format: "$%.2f", model.estApiValueUsd ?? 0))
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                            }
                            .padding(.vertical, 8)
                            Divider().overlay(TokenlyPalette.divider)
                        }
                    }

                    HStack {
                        Text("Recorded direct charges")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Spacer()
                        Text("Unavailable")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
                .tokenlyCard(fillRow: true)
            }
        }
    }

    private func financeKpi(label: String, value: String, accent: Color, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)
            Text(value).tokenlyMetricTransition(value)
                .font(.system(size: 25, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accent)
            Text(sub)
                .font(.system(size: 12))
                .foregroundStyle(TokenlyPalette.textSecondary)
                .lineLimit(2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TokenlyPalette.surface)
    }
}

// MARK: - Insights View

struct InsightsView: View {
    @Bindable var store: TokenlyStore

    private struct InsightItem: Identifiable {
        let id = UUID()
        let category: String
        let severity: String
        let severityColor: Color
        let title: String
        let detail: String
        let actionLabel: String
        let action: () -> Void
    }

    var body: some View {
        let items: [InsightItem] = [
            InsightItem(
                category: "Attribution Gap",
                severity: "Actionable",
                severityColor: TokenlyPalette.amber,
                title: "46.8% of 7-day volume (253.76M tokens) is unassigned to a project",
                detail: "Five Antigravity sessions — led by a 253.57M run on 24 Nov at 11:39 PM — were recorded outside a mapped workspace directory.",
                actionLabel: "Inspect unassigned sessions",
                action: { store.inspectProjectActivity("Unassigned") }
            ),
            InsightItem(
                category: "Cache Efficiency",
                severity: "Optimal",
                severityColor: TokenlyPalette.green,
                title: "97.7% prompt cache reuse across 540.92M recorded input tokens",
                detail: "GPT 6.2 Sol (98.7% cached) and Gemini 3.8 Flash Medium (96.8% cached) kept fresh input down to 12.45M tokens.",
                actionLabel: "Compare model cache rates",
                action: { store.activePage = .models }
            ),
            InsightItem(
                category: "Quota Pacing",
                severity: "Watch",
                severityColor: TokenlyPalette.indigo,
                title: "Antigravity Claude & GPT weekly window is at 51.1% consumed with 5 days left",
                detail: "Your Codex weekly window remains 99% free despite 266.43M tokens on Tokenly today. Shifting heavy non-Claude refactors keeps Antigravity comfortably under cap.",
                actionLabel: "Open provider quotas",
                action: { store.activePage = .providers }
            ),
            InsightItem(
                category: "Connector Health",
                severity: "Setup Needed",
                severityColor: TokenlyPalette.textMuted,
                title: "Claude Code status line is not yet piping live quota telemetry",
                detail: "Configure the one-line statusLine bridge command in Providers or Settings to track Claude Code alongside Codex and Antigravity.",
                actionLabel: "Configure status line",
                action: { store.activePage = .providers }
            )
        ]

        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Usage insights")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text("Diagnostics derived directly from your 20–26 Nov recorded token telemetry")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    HStack(alignment: .center, spacing: 20) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(item.severity)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(item.severityColor)
                                Text("·").foregroundStyle(TokenlyPalette.controlBorder)
                                Text(item.category)
                                    .font(.system(size: 12))
                                    .foregroundStyle(TokenlyPalette.textMuted)
                            }
                            Text(item.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text(item.detail)
                                .font(.system(size: 13))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                        }

                        Spacer()

                        Button(item.actionLabel, action: item.action)
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(TokenlyPalette.surfaceMuted)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                            )
                    }
                    .padding(20)

                    if idx < items.count - 1 {
                        Divider().overlay(TokenlyPalette.divider)
                    }
                }
            }
            .tokenlySurface()
            .frame(maxWidth: 980)
        }
    }
}

// MARK: - Reports View

struct ReportsView: View {
    @Bindable var store: TokenlyStore
    @State private var exportedId: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Reports & exports")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text("Export structured CSV ledgers for expense reconciliation or local archival")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            VStack(spacing: 0) {
                reportRow(
                    id: "models-csv",
                    title: "Model usage & cache efficiency ledger",
                    meta: "8 models · 542.77M tokens · CSV",
                    action: { store.exportModelsCsv() }
                )
                Divider().overlay(TokenlyPalette.divider)
                reportRow(
                    id: "projects-csv",
                    title: "Project directory attribution report",
                    meta: "11 workspaces · Input/Output splits & Est. API value · CSV",
                    action: { store.exportProjectsCsv() }
                )
                Divider().overlay(TokenlyPalette.divider)
                reportRow(
                    id: "sessions-csv",
                    title: "Session activity log (20–26 Nov 2026)",
                    meta: "9 sessions · 3,147 responses · CSV",
                    action: { store.exportSessionsCsv() }
                )
            }
            .tokenlySurface()
            .frame(maxWidth: 920)
        }
    }

    private func reportRow(id: String, title: String, meta: String, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text(meta)
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }
            Spacer()
            Button {
                action()
                exportedId = id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    if exportedId == id { exportedId = nil }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: exportedId == id ? "checkmark" : "square.and.arrow.down")
                        .font(.system(size: 11.5))
                        .foregroundStyle(exportedId == id ? TokenlyPalette.green : TokenlyPalette.textPrimary)
                    Text(exportedId == id ? "Exported" : "Download CSV")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(TokenlyPalette.surfaceMuted)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }
}

// MARK: - Widgets Preview View

struct WidgetsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("macOS desktop & menu bar widgets")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text("SwiftUI WidgetKit gallery preview reflecting your live Codex and Antigravity quotas")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            TokenlyCardGrid(minimumColumnWidth: 310, spacing: 24, firstColumnShare: 0.6) {
                // systemSmall Preview
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("tokenly.")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Spacer()
                        Text("systemSmall")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("7-day recorded")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Text("542.77M")
                            .font(.system(size: 28, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("97.7% cache hit · $84.90")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.green)
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    HStack {
                        Text("5h reset")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Spacer()
                        Text(TokenlyFormat.countdown(store.fiveHourRemainingSeconds))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.indigo)
                    }
                }
                .tokenlyCard(fillRow: true)

                // systemMedium Preview
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("tokenly. · Provider Quotas & 7-Day Pulse")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Spacer()
                        Text("systemMedium")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }

                    HStack(alignment: .bottom, spacing: 28) {
                        VStack(spacing: 14) {
                            ForEach(store.providers.filter { $0.primaryWindow != nil }) { provider in
                                if let primary = provider.primaryWindow {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(provider.name)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(TokenlyPalette.textPrimary)
                                            Spacer()
                                            Text("\(primary.remainingPct.formatted(.number.precision(.fractionLength(0...1))))% left")
                                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                .monospacedDigit()
                                                .foregroundStyle(TokenlyPalette.textPrimary)
                                        }
                                        HairlineProgressBar(
                                            progress: primary.remainingPct,
                                            color: provider.id.tint(for: colorScheme),
                                            height: 6
                                        )
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)

                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(TokenlySampleData.daily7dSeries) { day in
                                let pct = day.totalM / 262.31
                                let barColor = day.codexM > day.antigravityM
                                    ? TokenlyAgentId.codex.tint(for: colorScheme)
                                    : TokenlyAgentId.antigravity.tint(for: colorScheme)

                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(day.totalM == 0 ? TokenlyPalette.track : barColor)
                                        .frame(height: 44)
                                        .tokenlyBarFill(pct, anchor: .bottom)
                                    Text(String(day.dayShort.prefix(1)))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(TokenlyPalette.textMuted)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(width: 220, height: 64, alignment: .bottom)
                    }
                }
                .tokenlyCard(fillRow: true)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore
    @State private var copied = false

    private let claudeCmd = #"claude config set --global statusLine.command "tokenly-bridge --agent claude-code --stdin""#

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Settings & local bridges")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text("Appearance, local Swift daemon watchers, and status-line hooks")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            // Appearance Switch
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Appearance mode")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("Preview tokenly. in crisp macOS Light or native Graphite Dark mode")
                        .font(.system(size: 12.5))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }
                Spacer()
                Button(store.isDarkMode ? "Switch to Light Mode" : "Switch to Dark Mode") {
                    store.toggleTheme()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(TokenlyPalette.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(TokenlyPalette.surfaceMuted)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                )
            }
            .tokenlyCard()

            // Claude Code Status Line Hook
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Claude Code status line bridge")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("Run this once in Terminal to stream live Claude Code usage and quota windows into tokenly.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }

                HStack {
                    Text(claudeCmd)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        store.copyToPasteboard(claudeCmd)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copied = false }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11.5))
                                .foregroundStyle(copied ? TokenlyPalette.green : TokenlyPalette.textPrimary)
                            Text(copied ? "Copied" : "Copy")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(TokenlyPalette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(TokenlyPalette.surfaceMuted)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(TokenlyPalette.border, lineWidth: 1)
                )
            }
            .tokenlyCard()

            // Connected Local Sources
            VStack(spacing: 0) {
                HStack {
                    Text("Provider telemetry status")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)

                Divider().overlay(TokenlyPalette.divider)

                ForEach(Array(store.providers.enumerated()), id: \.element.id) { idx, provider in
                    HStack {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(provider.id.tint(for: colorScheme))
                                .frame(width: 10, height: 10)
                            Text(provider.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                        Spacer()
                        Text(provider.lifetimeTokensM > 0
                             ? "\(TokenlyFormat.volume(provider.lifetimeTokensM)) lifetime recorded"
                             : "Waiting for first event")
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)

                    if idx < store.providers.count - 1 {
                        Divider().overlay(TokenlyPalette.divider)
                    }
                }
            }
            .tokenlySurface()
        }
        .frame(maxWidth: 920)
    }
}
