import SwiftUI
import Charts

// MARK: - Finances View

struct FinancesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore
    @State private var ledger: BillingLedger?
    @State private var scenario: Double?
    @State private var showCustomPlanForm = false
    @State private var customPlanName = ""
    @State private var customPlanAmount = ""
    @State private var customPlanProvider: TokenlyAgentId? = nil
    @State private var planSaveError: String?

    private struct PlanPreset: Identifiable {
        let id: String
        let name: String
        let amount: Decimal
        let agent: TokenlyAgentId

        static let defaults: [PlanPreset] = [
            PlanPreset(id: "chatgpt-plus", name: "ChatGPT Plus", amount: 20, agent: .codex),
            PlanPreset(id: "chatgpt-pro", name: "ChatGPT Pro", amount: 200, agent: .codex),
            PlanPreset(id: "claude-pro", name: "Claude Pro", amount: 20, agent: .claudeCode),
            PlanPreset(id: "claude-max-100", name: "Claude Max", amount: 100, agent: .claudeCode),
            PlanPreset(id: "claude-max-200", name: "Claude Max 20×", amount: 200, agent: .claudeCode),
            PlanPreset(id: "google-ai-pro", name: "Google AI Pro", amount: 20, agent: .antigravity)
        ]
    }

    private var savedPlans: [TrackedSubscription] {
        (ledger?.subscriptions ?? []).filter {
            store.agentFilter == nil || $0.provider == store.agentFilter?.providerID
        }
    }

    private var monthlyPlanCost: Double? {
        if let scenario { return scenario }
        let plans = savedPlans
        guard !plans.isEmpty, plans.allSatisfy({ $0.currencyCode == "USD" }) else { return nil }
        return NSDecimalNumber(decimal: plans.reduce(Decimal.zero) { $0 + $1.monthlyAmount }).doubleValue
    }

    private var projected30dApiValue: Double? {
        guard let start = store.query.start ?? store.workspace?.first else { return nil }
        let calendar = store.query.calendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: store.query.today).day ?? 0
        return store.totals.usdEstimate.map { $0 * 30 / Double(max(1, days + 1)) }
    }

    private var roiMultipleLabel: String {
        guard let projected = projected30dApiValue, let cost = monthlyPlanCost, cost > 0 else {
            return "—"
        }
        return String(format: "%.1f×", projected / cost)
    }

    private var accentColor: Color {
        store.agentFilter?.tint(for: colorScheme) ?? TokenlyPalette.green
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
            TokenlyHeader {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Finances & subscription ROI")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text(store.readStatus ?? "Compare your monthly subscription plans against API-equivalent token value and prompt cache savings")
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }
            } actions: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        TokenlyAgentMenuPicker(selection: $store.agentFilter)
                        RangeSegmentedPicker(selection: $store.range)
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: 8) {
                        TokenlyAgentMenuPicker(selection: $store.agentFilter)
                        RangeSegmentedPicker(selection: $store.range)
                    }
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
                    label: "Prompt cache savings · \(store.range.label)",
                    value: TokenlyFormat.usd(store.totals.usdCacheSavings, isPartial: store.totals.partiallyPriced),
                    accent: TokenlyPalette.green,
                    sub: "Saved vs. paying full uncached input rates"
                )
                financeKpi(
                    label: "30-day plan ROI multiple",
                    value: roiMultipleLabel,
                    accent: TokenlyPalette.indigo,
                    sub: monthlyPlanCost.map { "vs. \(TokenlyFormat.usd($0))/mo plan benchmark" } ?? "Add a subscription plan below"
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

            // Cumulative Value Chart + My Subscriptions & Benchmark
            TokenlyCardGrid(minimumColumnWidth: 310, spacing: 24, firstColumnShare: 0.58) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cumulative API-equivalent value")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("\(store.range.label) · Priced responses in USD (catalog estimate, not an invoice)")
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
                            .foregroundStyle(accentColor.opacity(0.16))
                            .accessibilityHidden(true)

                            LineMark(
                                x: .value("Day", pt.day),
                                y: .value("Cumulative USD", pt.cumulativeUsd)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .foregroundStyle(accentColor)

                            if points.count == 1 {
                                PointMark(x: .value("Date", pt.day), y: .value("Cumulative USD", pt.cumulativeUsd))
                                    .foregroundStyle(accentColor)
                                    .accessibilityHidden(true)
                            }
                        }

                        if let monthlyPlanCost {
                            RuleMark(y: .value("Monthly Plan Cost", monthlyPlanCost))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                .foregroundStyle(TokenlyPalette.red)
                                .annotation(position: .top, alignment: .leading) {
                                    Text("Plan spend " + TokenlyFormat.usd(monthlyPlanCost))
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

                // My Subscriptions & Benchmark
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("My subscriptions & benchmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Spacer()
                        Button {
                            showCustomPlanForm.toggle()
                        } label: {
                            Label(showCustomPlanForm ? "Close" : "Custom plan", systemImage: showCustomPlanForm ? "xmark" : "plus")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.greenText)
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    if showCustomPlanForm {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TextField("Plan name (e.g. Claude Max)", text: $customPlanName)
                                    .textFieldStyle(.roundedBorder)
                                TextField("$/mo", text: $customPlanAmount)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 72)
                            }
                            HStack {
                                TokenlyAgentMenuPicker(selection: $customPlanProvider)
                                Spacer()
                                Button("Add plan") { addCustomPlan() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(TokenlyPalette.green)
                                    .disabled(customPlanName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(10)
                        .background(TokenlyPalette.surfaceMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Quick-add plans")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textMuted)
                            FlowPresetsBar(presets: PlanPreset.defaults, onSelect: addPresetPlan)
                        }
                    }

                    if !savedPlans.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(savedPlans) { plan in
                                HStack {
                                    if let provider = plan.provider {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(TokenlyAgentId(provider).tint(for: colorScheme))
                                            .frame(width: 8, height: 8)
                                    }
                                    Text(plan.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(TokenlyPalette.textPrimary)
                                    Spacer()
                                    Text(BillingAmount.format(plan.monthlyAmount, currency: plan.currencyCode) + "/mo")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(TokenlyPalette.textSecondary)
                                    Button {
                                        removePlan(plan.id)
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                            .font(.system(size: 12))
                                            .foregroundStyle(TokenlyPalette.textMuted)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Remove \(plan.name)")
                                }
                                .padding(.vertical, 6)
                                Divider().overlay(TokenlyPalette.divider)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(scenario == nil ? "Monthly plan benchmark" : "What-if scenario benchmark")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Spacer()
                            if scenario != nil {
                                Button("Reset") { scenario = nil }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11))
                                    .foregroundStyle(TokenlyPalette.blue)
                            }
                            Text(TokenlyFormat.usd(monthlyPlanCost))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textPrimary)
                        }
                        Slider(value: Binding(get: { monthlyPlanCost ?? 0 }, set: { scenario = $0 }), in: 0...max(250, monthlyPlanCost ?? 0), step: 5)
                            .accessibilityLabel("Hypothetical monthly budget in USD")
                            .tint(TokenlyPalette.green)
                    }

                    VStack(spacing: 0) {
                        ForEach(store.models.filter { $0.estApiValueUsd != nil }.prefix(5)) { model in
                            HStack {
                                Text(model.model)
                                    .font(.system(size: 12))
                                    .foregroundStyle(TokenlyPalette.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(TokenlyFormat.usd(model.estApiValueUsd, isPartial: model.totals.partiallyPriced))
                                    .font(.system(size: 12, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                            }
                            .padding(.vertical, 6)
                            Divider().overlay(TokenlyPalette.divider)
                        }
                    }
                }
                .tokenlyCard(fillRow: true)
            }
        }
        .task { ledger = try? await BillingLedgerStore.shared.load() }
        .alert("Couldn’t save subscription plan", isPresented: Binding(
            get: { planSaveError != nil }, set: { if !$0 { planSaveError = nil } }
        )) { Button("OK") {} } message: { Text(planSaveError ?? "") }
    }

    private func addPresetPlan(_ preset: PlanPreset) {
        let plan = TrackedSubscription(provider: preset.agent.providerID, name: preset.name,
                                       amount: preset.amount, currencyCode: "USD", cadence: .monthly, renewal: nil)
        Task {
            do {
                ledger = try await BillingLedgerStore.shared.save(plan)
                scenario = nil
            } catch {
                planSaveError = "Verify the plan name and positive USD amount."
            }
        }
    }

    private func addCustomPlan() {
        guard let amount = Decimal(string: customPlanAmount.trimmingCharacters(in: .whitespacesAndNewlines), locale: Locale(identifier: "en_US_POSIX"))
            ?? (try? Decimal(customPlanAmount, format: .number, lenient: false)),
              amount >= 0 else {
            planSaveError = "Enter a valid monthly USD amount."
            return
        }
        let plan = TrackedSubscription(provider: customPlanProvider?.providerID,
                                       name: customPlanName.trimmingCharacters(in: .whitespacesAndNewlines),
                                       amount: amount, currencyCode: "USD", cadence: .monthly, renewal: nil)
        Task {
            do {
                ledger = try await BillingLedgerStore.shared.save(plan)
                scenario = nil
                customPlanName = ""
                customPlanAmount = ""
                showCustomPlanForm = false
            } catch {
                planSaveError = "Enter a plan name (1–100 characters) and valid USD amount."
            }
        }
    }

    private func removePlan(_ id: UUID) {
        Task { ledger = try? await BillingLedgerStore.shared.removeSubscription(id) }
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

    private struct FlowPresetsBar: View {
        let presets: [PlanPreset]
        let onSelect: (PlanPreset) -> Void

        var body: some View {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), spacing: 6)], spacing: 6) {
                ForEach(presets) { preset in
                    Button {
                        onSelect(preset)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("\(preset.name) $\(NSDecimalNumber(decimal: preset.amount).intValue)")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(TokenlyPalette.surfaceMuted)
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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
                Text("Toggle floating desktop widgets directly or preview WidgetKit gallery cards")
                    .font(.system(size: 13))
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }

            if let manager = store.desktopWidgetManager {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Floating Desktop Widgets")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                        ForEach(DesktopWidgetKind.allCases) { kind in
                            let active = manager.isEnabled(kind)
                            Button {
                                manager.toggle(kind)
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: active ? "checkmark.circle.fill" : "plus.circle")
                                        .font(.system(size: 15))
                                        .foregroundStyle(active ? TokenlyPalette.green : TokenlyPalette.textMuted)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(kind.rawValue)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(TokenlyPalette.textPrimary)
                                        Text(kind.subtitle)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(TokenlyPalette.textMuted)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                                .background(
                                    active ? TokenlyPalette.green.opacity(0.08) : TokenlyPalette.surfaceMuted,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(active ? TokenlyPalette.green.opacity(0.4) : TokenlyPalette.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .tokenlyCard()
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
    @AppStorage("hudShowMenuBar") private var showMenuBarHUD = true
    @Bindable var store: TokenlyStore
    @State private var sourceDetails: TokenlyAgentId?
    @State private var folderError = false
    @State private var copied = false
    @State private var customRates: [String: ModelRateRule] = PricingCatalog.customRates
    @State private var newModelID = ""
    @State private var newFreshRate = ""
    @State private var newCachedRate = ""
    @State private var newOutputRate = ""
    @State private var rateSaveError: String?
    @State private var licenseKeyInput = ""

    private var claudeCmd: String { store.claudeSetup ?? "Setup unavailable" }

    private var unpricedModels: [ModelUsageEntry] {
        store.models.filter { $0.estApiValueUsd == nil }
    }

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

            // Schema & Custom Model Pricing
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pricing & schema manifest")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                        Text("Catalog \(PricingCatalog.version) · Prefix matching & custom per-million USD rates keep estimates accurate as new models ship")
                            .font(.system(size: 12.5))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                    }
                    Spacer()
                }

                if !unpricedModels.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Unpriced models seen in current period (click to prefill):")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.amber)
                        HStack(spacing: 6) {
                            ForEach(unpricedModels.prefix(4)) { entry in
                                Button(entry.model) {
                                    newModelID = entry.model
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(TokenlyPalette.amber.opacity(0.12))
                                .foregroundStyle(TokenlyPalette.amber)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("Model ID or prefix (e.g. claude-sonnet-5)", text: $newModelID)
                        .textFieldStyle(.roundedBorder)
                    TextField("Fresh $/M", text: $newFreshRate)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 84)
                    TextField("Cached $/M", text: $newCachedRate)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 84)
                    TextField("Output $/M", text: $newOutputRate)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 84)
                    Button("Save rate") { saveCustomRate() }
                        .buttonStyle(.borderedProminent)
                        .tint(TokenlyPalette.green)
                        .disabled(newModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !customRates.isEmpty {
                    Divider().overlay(TokenlyPalette.divider)
                    ForEach(customRates.keys.sorted(), id: \.self) { modelKey in
                        if let rate = customRates[modelKey] {
                            HStack {
                                Text(modelKey)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                                Spacer()
                                Text("$\(rate.fresh)/M fresh · $\(rate.cached)/M cache · $\(rate.output)/M out")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(TokenlyPalette.textSecondary)
                                Button {
                                    removeCustomRate(modelKey)
                                } label: {
                                    Image(systemName: "xmark.circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(TokenlyPalette.textMuted)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .tokenlyCard()

            // Card 3: Agent Keep-Awake (Tier 1)
            if let wake = store.wakeController {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Agent Keep-Awake")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text("Prevents macOS display and idle sleep while coding agents run or on a timed sprint. Lid-closed clamshell requires an external display or power adapter.")
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(wake.isAssertionHeld ? TokenlyPalette.green : TokenlyPalette.textMuted)
                                .frame(width: 7, height: 7)
                            Text(wake.isAssertionHeld ? "Awake held" : "Standing by")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(wake.isAssertionHeld ? TokenlyPalette.greenText : TokenlyPalette.textSecondary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            (wake.isAssertionHeld ? TokenlyPalette.green : TokenlyPalette.textMuted).opacity(0.12),
                            in: Capsule()
                        )
                    }

                    HStack(spacing: 8) {
                        let remainingSecs = wake.evaluation.remainingManualSeconds ?? 0
                        let hasDeadline = wake.mode == .timed && wake.manualUntil != nil
                        wakeOptionPill("Off", active: wake.mode == .off) { wake.turnOff() }
                        wakeOptionPill("Auto when agents run", active: wake.mode == .smartAuto) { wake.enableSmartAuto() }
                        wakeOptionPill("30m", active: hasDeadline && remainingSecs <= 1_800) { wake.enableManual(durationMinutes: 30) }
                        wakeOptionPill("1h", active: hasDeadline && remainingSecs > 1_800 && remainingSecs <= 3_600) { wake.enableManual(durationMinutes: 60) }
                        wakeOptionPill("2h", active: hasDeadline && remainingSecs > 3_600) { wake.enableManual(durationMinutes: 120) }
                        wakeOptionPill("Until off", active: wake.mode == .timed && wake.manualUntil == nil) { wake.enableManual(durationMinutes: nil) }
                    }

                    HStack(spacing: 12) {
                        Text(wake.evaluation.reason)
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        Spacer()
                        if wake.powerStatus.hasBattery {
                            let powerText = wake.powerStatus.isOnACPower
                                ? "AC power"
                                : "Battery \(wake.powerStatus.batteryPercent.map { "\($0)%" } ?? "")"
                            Text(powerText)
                                .font(.system(size: 11.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        if !wake.activeProcesses.isEmpty {
                            Text("Running: \(wake.activeProcesses.map(\.quotaName).sorted().joined(separator: ", "))")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.greenText)
                        }
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    HStack(spacing: 18) {
                        Toggle(
                            "AC power only",
                            isOn: Binding(
                                get: { wake.acPowerOnly },
                                set: { wake.acPowerOnly = $0 }
                            )
                        )
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12.5))

                        Stepper(
                            value: Binding(
                                get: { wake.minimumBatteryPercent },
                                set: { wake.minimumBatteryPercent = $0 }
                            ),
                            in: 10...50,
                            step: 5
                        ) {
                            Text("Battery safety floor: \(wake.minimumBatteryPercent)%")
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                        }

                        Spacer()

                        Toggle(
                            "Notify on agent run completion",
                            isOn: Binding(
                                get: { wake.notifyOnRunComplete },
                                set: { wake.notifyOnRunComplete = $0 }
                            )
                        )
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12.5))
                    }
                    .foregroundStyle(TokenlyPalette.textSecondary)
                }
                .tokenlyCard()
            }

            // Card 4: Focus / Builder's Mode
            if let monitor = store.quotaMonitor {
                let focus = monitor.focusConfig
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Focus / Builder’s Mode")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text("Reminds you when 5-hour sprints or weekly limits are close to resetting while plenty of allowance remains unused.")
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        Spacer()
                        Toggle(
                            "Active",
                            isOn: Binding(
                                get: { focus.isEnabled },
                                set: { enabled in monitor.updateFocusConfig { $0.isEnabled = enabled } }
                            )
                        )
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }

                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("5-hour sprint alert lead")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            HStack(spacing: 6) {
                                ForEach([60, 90, 120], id: \.self) { mins in
                                    wakeOptionPill("\(mins)m", active: focus.sprintThresholdMinutes == mins) {
                                        monitor.updateFocusConfig { $0.sprintThresholdMinutes = mins }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Weekly reset alert lead")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            HStack(spacing: 6) {
                                ForEach([24, 48, 72], id: \.self) { hrs in
                                    wakeOptionPill("\(hrs)h", active: focus.weeklyThresholdHours == hrs) {
                                        monitor.updateFocusConfig { $0.weeklyThresholdHours = hrs }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Quiet hours")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textSecondary)
                            HStack(spacing: 6) {
                                wakeOptionPill("Always on", active: focus.quietHoursStartHour == nil) {
                                    monitor.updateFocusConfig {
                                        $0.quietHoursStartHour = nil
                                        $0.quietHoursEndHour = nil
                                    }
                                }
                                wakeOptionPill("Night 23–07", active: focus.quietHoursStartHour == 23 && focus.quietHoursEndHour == 7) {
                                    monitor.updateFocusConfig {
                                        $0.quietHoursStartHour = 23
                                        $0.quietHoursEndHour = 7
                                    }
                                }
                            }
                        }
                    }

                    Divider().overlay(TokenlyPalette.divider)

                    HStack(spacing: 12) {
                        Toggle(
                            "Deliver macOS notifications for low quotas & Focus nudges",
                            isOn: Binding(
                                get: { monitor.notificationsEnabled },
                                set: { monitor.setNotificationsEnabled($0) }
                            )
                        )
                        .toggleStyle(.checkbox)
                        .disabled(monitor.isRequestingNotifications)
                        .font(.system(size: 12.5))
                        .foregroundStyle(TokenlyPalette.textSecondary)

                        Spacer()

                        if monitor.notificationAuthorization == .denied {
                            HStack(spacing: 8) {
                                Text("Blocked in System Settings")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(TokenlyPalette.red)
                                Button("Open Notification Settings") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .tokenlyControlSurface()
                            }
                        } else {
                            Button("Send test notification") {
                                monitor.sendTestNotification()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .tokenlyControlSurface()
                        }
                    }
                }
                .tokenlyCard()
            }
            // Card 5: HUD, Notch & Screen-Edge Dock
            if let edgeHUD = store.edgeHUDController {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("HUD, Notch & Screen-Edge Dock")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            Text("Choose your macOS Notch / Dynamic Island, Menu Bar Command HUD, and Left/Right screen-edge hover docks.")
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            if let notchHUD = store.notchHUDController, notchHUD.isEnabled {
                                Button("Preview Notch") {
                                    notchHUD.previewNotch()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .tokenlyControlSurface()
                            }
                            if edgeHUD.leftEdgeEnabled || edgeHUD.rightEdgeEnabled {
                                Button("Preview Edge Dock") {
                                    edgeHUD.previewEdgeDock()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .tokenlyControlSurface()
                            }
                        }
                    }

                    HStack(spacing: 18) {
                        if let notchHUD = store.notchHUDController {
                            Toggle(
                                "Notch / Dynamic Island",
                                isOn: Binding(
                                    get: { notchHUD.isEnabled },
                                    set: { notchHUD.isEnabled = $0 }
                                )
                            )
                            .toggleStyle(.checkbox)
                        }

                        Toggle("Menu Bar HUD", isOn: $showMenuBarHUD)
                            .toggleStyle(.checkbox)

                        Toggle(
                            "Left edge",
                            isOn: Binding(
                                get: { edgeHUD.leftEdgeEnabled },
                                set: { edgeHUD.leftEdgeEnabled = $0 }
                            )
                        )
                        .toggleStyle(.checkbox)

                        Toggle(
                            "Right edge",
                            isOn: Binding(
                                get: { edgeHUD.rightEdgeEnabled },
                                set: { edgeHUD.rightEdgeEnabled = $0 }
                            )
                        )
                        .toggleStyle(.checkbox)

                        Spacer()
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(TokenlyPalette.textSecondary)

                    Divider().overlay(TokenlyPalette.divider)

                    HStack(spacing: 24) {
                        Toggle(
                            "Auto-hide Screen-Edge dock until cursor hovers",
                            isOn: Binding(
                                get: { edgeHUD.edgeAutoHide },
                                set: { edgeHUD.edgeAutoHide = $0 }
                            )
                        )
                        .toggleStyle(.checkbox)

                        if let notchHUD = store.notchHUDController {
                            Toggle(
                                "Auto-hide Notch / Island until hovered",
                                isOn: Binding(
                                    get: { notchHUD.autoHide },
                                    set: { notchHUD.autoHide = $0 }
                                )
                            )
                            .toggleStyle(.checkbox)
                        }

                        Spacer()
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                }
                .tokenlyCard()
            }

            // Card 6: 2-Day Free Trial & $4.99 Lifetime License
            if let license = store.licenseController {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Tokenly License & 2-Day Trial")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TokenlyPalette.textPrimary)
                            switch license.status {
                            case let .licensed(keyMask, email):
                                Text("Lifetime license active · \(keyMask)\(email.map { " (\($0))" } ?? "")")
                                    .font(.system(size: 12))
                                    .foregroundStyle(TokenlyPalette.greenText)
                            case let .trialActive(hours, mins):
                                Text("2-day free trial active · \(hours)h \(mins)m remaining before activation is required ($4.99 USD lifetime).")
                                    .font(.system(size: 12))
                                    .foregroundStyle(TokenlyPalette.textMuted)
                            case .trialExpired:
                                Text("2-day trial expired. Existing local history stays readable; enter a $4.99 lifetime key to resume full access.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(TokenlyPalette.amber)
                            }
                        }
                        Spacer()
                        if !license.status.allowsFullAccess || license.state.activatedKey == nil {
                            Button("Buy Lifetime ($4.99)") {
                                license.openCheckout()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .tokenlyControlSurface()
                        }
                    }

                    if case .licensed = license.status {
                        HStack {
                            Spacer()
                            Button("Deactivate on this Mac") {
                                license.deactivate()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(TokenlyPalette.textSecondary)
                        }
                    } else {
                        HStack(spacing: 8) {
                            TextField("Paste license key (e.g. TKNLY-XXXX-XXXX or TKN1.…)", text: $licenseKeyInput)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .tokenlyControlSurface()

                            Button(license.isActivating ? "Activating…" : "Activate") {
                                let entered = licenseKeyInput
                                Task {
                                    await license.activate(rawKey: entered)
                                    if case .licensed = license.status {
                                        licenseKeyInput = ""
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(TokenlyPalette.greenText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(TokenlyPalette.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .disabled(license.isActivating || licenseKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if let err = license.lastError {
                            Text(err)
                                .font(.system(size: 11.5))
                                .foregroundStyle(TokenlyPalette.red)
                        }
                    }
                }
                .tokenlyCard()
            }
        }
        .frame(maxWidth: 920)
        .task {
            customRates = (try? await CustomPricingStore.shared.load()) ?? PricingCatalog.customRates
        }
        .alert("Couldn’t save custom model rate", isPresented: Binding(
            get: { rateSaveError != nil }, set: { if !$0 { rateSaveError = nil } }
        )) { Button("OK") {} } message: { Text(rateSaveError ?? "") }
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

    private func saveCustomRate() {
        let model = newModelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let fresh = Decimal(string: newFreshRate.trimmingCharacters(in: .whitespacesAndNewlines), locale: Locale(identifier: "en_US_POSIX")),
              let cached = Decimal(string: newCachedRate.trimmingCharacters(in: .whitespacesAndNewlines), locale: Locale(identifier: "en_US_POSIX")),
              let output = Decimal(string: newOutputRate.trimmingCharacters(in: .whitespacesAndNewlines), locale: Locale(identifier: "en_US_POSIX")),
              !model.isEmpty else {
            rateSaveError = "Enter a model ID and valid non-negative USD rates per million tokens."
            return
        }
        let rule = ModelRateRule(fresh: fresh, cached: cached, output: output)
        guard rule.isValid else {
            rateSaveError = "Rates must be non-negative decimal numbers."
            return
        }
        Task {
            if let updated = try? await CustomPricingStore.shared.save(model: model, rate: rule) {
                customRates = updated
                newModelID = ""
                newFreshRate = ""
                newCachedRate = ""
                newOutputRate = ""
                store.reloadPricing()
            }
        }
    }

    private func removeCustomRate(_ key: String) {
        Task {
            if let updated = try? await CustomPricingStore.shared.remove(model: key) {
                customRates = updated
                store.reloadPricing()
            }
        }
    }

    private func wakeOptionPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                active ? TokenlyPalette.segmentedActive : TokenlyPalette.segmentedBg,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(active ? TokenlyPalette.green.opacity(0.45) : TokenlyPalette.controlBorder, lineWidth: 1)
            )
    }
}
