import SwiftUI
import Charts

// MARK: - Finances View

struct FinancesView: View {
    @Bindable var store: TokenlyStore
    @State private var ledger: BillingLedger?
    @State private var scenario: Double?
    @State private var showingBilling = false

    private var monthlyPlanCost: Double? {
        if let scenario { return scenario }
        let plans = ledger?.subscriptions.filter { store.agentFilter == nil || $0.provider == store.agentFilter?.providerID } ?? []
        guard !plans.isEmpty, plans.allSatisfy({ $0.currencyCode == "USD" }) else { return nil }
        return NSDecimalNumber(decimal: plans.reduce(Decimal.zero) { $0 + $1.monthlyAmount }).doubleValue
    }

    private var projected30dApiValue: Double? {
        guard let start = store.query.start ?? store.workspace?.first else { return nil }
        let calendar = store.query.calendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: store.query.today).day ?? 0
        return store.totals.usdEstimate.map { $0 * 30 / Double(max(1, days + 1)) }
    }

    private struct CumulativeCostPoint: Identifiable {
        let day: Date
        let cumulativeUsd: Double
        var id: Date { day }
    }

    private var cumulativeCostData: [CumulativeCostPoint] {
        var running = Decimal.zero
        return (store.workspace?.buckets ?? [:]).sorted { $0.key < $1.key }.compactMap { date, totals in
            guard let value = totals.estimatedCosts["USD"] else { return nil }
            running += value.amount
            return CumulativeCostPoint(day: date, cumulativeUsd: NSDecimalNumber(decimal: running).doubleValue)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Finances & API-equivalent value")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text(store.readStatus ?? "Compare seat subscription spend against equivalent pay-per-token API pricing across priced responses")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            Button("Billing connections", systemImage: "creditcard") { showingBilling = true }
                .disabled(store.billing == nil)
                .sheet(isPresented: $showingBilling, onDismiss: {
                    Task { ledger = try? await BillingLedgerStore.shared.load() }
                }) {
                    if let usage = store.usage, let quotas = store.quotaMonitor,
                       let projects = store.projectModel, let billing = store.billing {
                        VStack(alignment: .trailing, spacing: 0) {
                            Button("Done") { showingBilling = false }
                                .keyboardShortcut(.cancelAction)
                                .padding([.top, .trailing])
                            BillingDashboard(usage: usage, quotas: quotas, projects: projects, billing: billing)
                        }
                        .frame(minWidth: 600, idealWidth: 740, minHeight: 450, idealHeight: 580)
                    }
                }

            // 4-Column Financial KPI Strip
            TokenlyCardGrid(minimumColumnWidth: 190, maximumColumns: 4, spacing: 1) {
                financeKpi(
                    label: "API-equivalent value · \(store.range.label)",
                    value: TokenlyFormat.usd(store.totals.usdEstimate),
                    accent: TokenlyPalette.textPrimary,
                    sub: "\(store.totals.estimatedCosts["USD"]?.recordedRequests ?? 0) of \(store.totals.requestCount) responses priced"
                )
                financeKpi(
                    label: "30-Day API Run-Rate",
                    value: TokenlyFormat.usd(projected30dApiValue, isPartial: store.totals.partiallyPriced),
                    accent: TokenlyPalette.textPrimary,
                    sub: "Projected from the selected period"
                )
                financeKpi(
                    label: "Projected value above budget",
                    value: TokenlyFormat.usd(projected30dApiValue.flatMap { value in monthlyPlanCost.map { value - $0 } }, isPartial: store.totals.partiallyPriced),
                    accent: TokenlyPalette.green,
                    sub: "API-equivalent projection less monthly benchmark"
                )
                financeKpi(
                    label: "Recorded input cached",
                    value: TokenlyFormat.percent(store.totals.cachePercent),
                    accent: TokenlyPalette.textPrimary,
                    sub: "\(TokenlyFormat.count(store.totals.cachedInput.value)) cached · \(TokenlyFormat.count(store.totals.freshInput.value)) fresh"
                )
            }
            .background(TokenlyPalette.divider)
            .tokenlySurface()

            // Cumulative Spend Chart + Seat Budget Benchmark
            TokenlyCardGrid(minimumColumnWidth: 310, spacing: 24, firstColumnShare: 0.6) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cumulative API-equivalent value")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("\(store.range.label) · Priced responses in USD")
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    let points = cumulativeCostData
                    Chart {
                        ForEach(points) { pt in
                            AreaMark(
                                x: .value("Day", pt.day),
                                y: .value("Cumulative USD", pt.cumulativeUsd)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(TokenlyPalette.green.opacity(0.16))
                            .accessibilityHidden(true)

                            LineMark(
                                x: .value("Day", pt.day),
                                y: .value("Cumulative USD", pt.cumulativeUsd)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .foregroundStyle(TokenlyPalette.green)

                            if points.count == 1 {
                                PointMark(x: .value("Date", pt.day), y: .value("Cumulative USD", pt.cumulativeUsd))
                                    .foregroundStyle(TokenlyPalette.green)
                                    .accessibilityHidden(true)
                            }
                        }

                        if let monthlyPlanCost {
                            RuleMark(y: .value("Seat Cost", monthlyPlanCost))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                .foregroundStyle(TokenlyPalette.red)
                                .annotation(position: .top, alignment: .leading) {
                                    Text("Budget " + TokenlyFormat.usd(monthlyPlanCost))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(TokenlyPalette.red)
                                }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { val in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                                .foregroundStyle(TokenlyPalette.divider)
                            AxisValueLabel {
                                if let num = val.as(Double.self) {
                                    Text(num.formatted(.currency(code: "USD").precision(.fractionLength(0...2))))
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
                            Text(scenario == nil ? "Monthly plan benchmark" : "Monthly scenario benchmark")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Spacer()
                            Text(TokenlyFormat.usd(monthlyPlanCost))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                        Slider(value: Binding(get: { monthlyPlanCost ?? 0 }, set: { scenario = $0 }), in: 0...max(250, monthlyPlanCost ?? 0), step: 1)
                            .accessibilityLabel("Hypothetical monthly budget in USD")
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
                                Text(TokenlyFormat.usd(model.estApiValueUsd, isPartial: model.totals.partiallyPriced))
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
                        Text(store.totals.recordedCharges)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textMuted)
                    }
                }
                .tokenlyCard(fillRow: true)
            }
        }
        .task { ledger = try? await BillingLedgerStore.shared.load() }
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
        var id: String { category }
        let category: String
        let severity: String
        let severityColor: Color
        let title: String
        let detail: String
        let actionLabel: String
        let action: () -> Void
    }

    var body: some View {
        var items: [InsightItem] = []
        if let unassigned = store.workspace?.projects[.unassigned]?.totals {
            items.append(InsightItem(category: "Project attribution", severity: "Review", severityColor: TokenlyPalette.amber,
                                     title: "\(unassigned.requestCount.formatted()) responses have no assigned project",
                                     detail: "\(TokenlyFormat.count(unassigned.knownTokens)) recorded tokens in this selection.",
                                     actionLabel: "Inspect sessions", action: { store.inspectProjectActivity("Unassigned") }))
        }
        if let percent = store.totals.cachePercent {
            items.append(InsightItem(category: "Input cache", severity: "Recorded", severityColor: TokenlyPalette.green,
                                     title: "\(TokenlyFormat.percent(percent)) of recorded input came from cache reads",
                                     detail: "\(TokenlyFormat.count(store.totals.cachedInput.value)) cached tokens across the selected agents and period.",
                                     actionLabel: "Compare models", action: { store.activePage = .models }))
        }
        if let provider = store.providers.filter({ $0.primaryWindow != nil && (store.agentFilter == nil || store.agentFilter == $0.id) })
            .min(by: { ($0.primaryWindow?.remainingPct ?? 100) < ($1.primaryWindow?.remainingPct ?? 100) }), let window = provider.primaryWindow {
            items.append(InsightItem(category: "Live allowance", severity: "Observed", severityColor: TokenlyPalette.indigo,
                                     title: "\(provider.name) · \(TokenlyFormat.percent(window.remainingPct)) remaining",
                                     detail: "\(window.label) · \(window.resetLabel)", actionLabel: "Provider quotas", action: { store.activePage = .providers }))
        }

        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Usage insights")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Text("Insights from recorded usage · \(store.range.label)")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            VStack(spacing: 0) {
                if items.isEmpty { Text(store.readStatus ?? "No insights available for this selection").padding(20) }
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
                Text(store.readStatus ?? "Export structured CSV ledgers for expense reconciliation or local archival")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            VStack(spacing: 0) {
                reportRow(
                    id: "models-csv",
                    title: "Model usage & cache efficiency ledger",
                    meta: "\(store.models.count) models · \(TokenlyFormat.count(store.totals.knownTokens)) recorded tokens · CSV",
                    action: { store.exportModelsCsv() }
                )
                Divider().overlay(TokenlyPalette.divider)
                reportRow(
                    id: "projects-csv",
                    title: "Project directory attribution report",
                    meta: "\(store.projects.count) workspaces · Input/Output splits & Est. API value · CSV",
                    action: { store.exportProjectsCsv() }
                )
                Divider().overlay(TokenlyPalette.divider)
                reportRow(
                    id: "sessions-csv",
                    title: "Session activity log · \(store.range.label)",
                    meta: "\(store.sessions.count) sessions · \(store.sessions.reduce(0) { $0 + $1.responses }) session responses · CSV",
                    action: { store.exportSessionsCsv() }
                )
            }
            .tokenlySurface()
            .frame(maxWidth: 920)
        }
    }

    private func reportRow(id: String, title: String, meta: String, action: @escaping () -> Bool) -> some View {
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
                guard action() else { return }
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
            .disabled(id == "projects-csv" ? store.projectModel?.directory == nil : store.workspace == nil)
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
                Text("SwiftUI WidgetKit gallery preview using recorded usage and observed quota windows")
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
                        Text("\(store.range.label) recorded")
                            .font(.system(size: 11))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Text(TokenlyFormat.count(store.totals.knownTokens))
                            .font(.system(size: 28, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("\(TokenlyFormat.percent(store.totals.cachePercent)) cached · \(TokenlyFormat.usd(store.totals.usdEstimate, isPartial: store.totals.partiallyPriced))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.green)
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    HStack {
                        Text("Next reset")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Spacer()
                        Text(store.nextReset)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.indigo)
                    }
                }
                .tokenlyCard(fillRow: true)

                // systemMedium Preview
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("tokenly. · Provider quotas & usage")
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
                            let buckets = (store.workspace?.buckets ?? [:]).sorted { $0.key < $1.key }.suffix(7)
                            let maximum = max(buckets.compactMap { $0.value.knownTokens }.max() ?? 0, 1)
                            ForEach(Array(buckets), id: \.key) { date, totals in
                                let pct = Double(totals.knownTokens ?? 0) / Double(maximum)
                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(pct == 0 ? TokenlyPalette.track : TokenlyPalette.green)
                                        .frame(height: 44)
                                        .tokenlyBarFill(pct, anchor: .bottom)
                                    Text(date.formatted(store.range == .today ? .dateTime.hour() : .dateTime.weekday(.narrow)))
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
    @State private var sourceDetails: TokenlyAgentId?
    @State private var folderError = false
    @State private var copied = false

    private var claudeCmd: String { store.claudeSetup ?? "Setup unavailable" }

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
                    Text("Add this statusLine entry to your Claude Code settings to capture reported quota windows.")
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
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(provider.lifetimeLabel)
                                .font(.system(size: 12, design: .monospaced))
                            Button(healthLabel(provider.id.providerID)) { sourceDetails = provider.id }
                                .buttonStyle(.link)
                                .accessibilityLabel("\(provider.name) import details, \(healthLabel(provider.id.providerID))")
                        }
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
        .popover(item: $sourceDetails) { agent in
            let provider = agent.providerID
            let status = store.usage?.importStatus(for: provider)
            VStack(alignment: .leading, spacing: 10) {
                Text(agent.displayName + " history").font(.headline)
                Text(healthLabel(provider))
                Text(sourceDescription(provider)).font(.caption)
                LabeledContent("Last check", value: status?.checkedAt?.formatted() ?? "Unavailable")
                LabeledContent("Last import of new usage", value: store.usage?.lastImport(for: provider)?.formatted() ?? "No timestamp recorded")
                if let report = status?.report {
                    Text("\(report.filesChecked) of \(report.filesFound) files checked · \(report.inserted) new responses")
                    Text("\(report.unsupportedFiles) unsupported or unmetered · \(report.filesWithSkippedRecords) with skipped records · \(report.missingPreviousFiles) previous files absent")
                        .font(.caption)
                }
                Button("Choose history folder…") {
                    guard let access = store.access, let projects = store.projectModel else { return }
                    do {
                        if try access.chooseFolder(for: provider) { store.usage?.refreshMonitoring(projects: projects, access: access) }
                    } catch { folderError = true }
                }
            }.padding().frame(width: 340)
        }
        .alert("Couldn’t access the selected folder", isPresented: $folderError) { Button("OK") {} }

    }
    private func healthLabel(_ provider: ProviderID) -> String {
        if store.access?.paused.contains(provider) == true { return "Paused" }
        let status = store.usage?.importStatus(for: provider)
        return status?.message ?? status?.report?.healthLabel ?? "Checking history…"
    }

    private func sourceDescription(_ provider: ProviderID) -> String {
        switch provider {
        case .codex: "Codex rollout JSONL in sessions and archived_sessions"
        case .claudeCode: "Claude Code main-session JSONL in projects"
        case .antigravity: "Antigravity brain conversation transcripts"
        case .geminiCLI: "Gemini CLI main-session JSONL in tmp project chats"
        }
    }
}
