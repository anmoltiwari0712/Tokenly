import SwiftUI
import UniformTypeIdentifiers

struct BillingDashboard: View {
    let usage: UsageOverviewModel
    let quotas: QuotaMonitor
    let projects: ProjectAnalyticsModel
    let billing: LiveBillingMonitor

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("billingCurrency") private var preferredCurrency = "USD"
    @State private var range: OverviewRange = .month
    @State private var provider: ProviderID?
    @State private var ledger: BillingLedger?
    @State private var editor: BillingEditor?
    @State private var removal: BillingRemoval?
    @State private var importing = false
    @State private var isSaving = false
    @State private var issue: String?
    @State private var financeResult: (range: OverviewRange, provider: ProviderID?, usage: FinanceUsage)?
    @State private var reportIssue = false
    @State private var snapshotEditor: APIBillingSnapshot?
    @State private var showAllProjects = false
    @State private var connectionEditor: BillingConnection?
    @State private var disconnecting: BillingConnection?
    @State private var showDetectedAccounts = true

    private enum FinanceSection: String, CaseIterable {
        case subscriptions = "Plans"
        case spending = "Spending"
        case value = "Value"
        case connections = "Connections"
    }
    @State private var sectionSelection: FinanceSection = .connections

    private struct ReportQuery: Equatable {
        let range: OverviewRange
        let provider: ProviderID?
        let revision: Int
    }

    private var palette: TokenlyPalette { TokenlyPalette(colorScheme: colorScheme) }
    private var finance: FinanceUsage? {
        guard let financeResult, financeResult.range == range, financeResult.provider == provider else { return nil }
        return financeResult.usage
    }
    private var providers: [ProviderID] { provider.map { [$0] } ?? ProviderID.allCases }
    private var now: Date { .now }
    private var start: Date? {
        guard range != .allTime else { return nil }
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1 - range.dayCount, to: calendar.startOfDay(for: now))
    }

    private var billingDayStart: Date? {
        guard range != .allTime else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(byAdding: .day, value: 1 - range.dayCount, to: calendar.startOfDay(for: now))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                DashboardHeading("Financial overview", "Plan commitments, recorded charges, and estimated usage value.")
                Picker("Finance section", selection: $sectionSelection) {
                    ForEach(FinanceSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                if sectionSelection == .spending || sectionSelection == .value || sectionSelection == .connections {
                    ViewThatFits(in: .horizontal) {
                        HStack { providerPicker; Spacer(); rangePicker }
                        VStack(alignment: .leading, spacing: 8) { providerPicker; rangePicker }
                    }
                }
                if sectionSelection == .subscriptions || sectionSelection == .spending { currencyPicker }
                if let issue {
                    Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                }
                if sectionSelection == .connections {
                    connectedBilling
                } else if let ledger {
                    switch sectionSelection {
                    case .subscriptions:
                        subscriptionContent(ledger)
                    case .spending:
                        costContent(ledger)
                    case .value:
                        projectContent
                        valueContent(ledger)
                    case .connections: EmptyView()
                    }
                } else if issue == nil {
                    ProgressView("Loading billing records…")
                } else {
                    Button("Retry") { Task { await load() } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(palette.background)
        .task { await load() }
        .task(id: ReportQuery(range: range, provider: provider, revision: projects.financeRevision)) {
            await loadFinance()
        }
        .sheet(item: $connectionEditor) { source in
            BillingConnectionSheet(source: source, billing: billing) { connectionEditor = nil }
        }
        .sheet(item: $snapshotEditor) { entry in
            APIBillingEditor(snapshot: entry, isSaving: isSaving) { draft in
                perform { try await BillingLedgerStore.shared.save(draft) }
            }
        }
        .sheet(item: $editor) { entry in
            BillingEditorSheet(entry: entry, preferredCurrency: preferredCurrency, isSaving: isSaving) { draft in
                save(draft)
            }
        }
        .confirmationDialog(disconnecting == nil ? "Remove this billing record?" : "Disconnect billing in Tokenly?",
            isPresented: Binding(get: { removal != nil || disconnecting != nil },
                                 set: { if !$0 { removal = nil; disconnecting = nil } })
        ) {
            if let disconnecting {
                Button("Disconnect", role: .destructive) { Task { await billing.disconnect(disconnecting) } }
            } else if let removal {
                Button("Remove", role: .destructive) { remove(removal) }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let file) = result {
                perform(failure: "Couldn’t import this file. Choose a complete, unpaginated OpenAI Costs API response.") {
                    try await BillingLedgerStore.shared.importOpenAIReport(file)
                }
            }
        }
    }

    private var connectedBilling: some View {
        section("Billing connections") {
            HStack {
                Text("Organization and account costs use complete UTC billing days.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await billing.refresh() } }
                    .disabled(!billing.busy.isEmpty || billing.checkingAccounts)
            }
            ForEach(BillingConnection.allCases.filter { $0.matches(provider) }) { source in
                Divider()
                connectionRow(source)
            }
            Divider()
            DisclosureGroup("Detected accounts and credits", isExpanded: $showDetectedAccounts) {
                VStack(alignment: .leading, spacing: 8) {
                    metric("Codex · Account", billing.codexPlan ?? "Plan unavailable")
                    metric("Claude Code · Account", billing.claudePlan ?? "Sign-in unavailable")
                    metric("Antigravity · AI credits", billing.antigravityCredits?.formatted() ?? "Unavailable")
                    if let observed = billing.creditsObservedAt {
                        Text("Antigravity CLI · \(observed.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Subscription charges and renewal dates come from your billing portal or a manually tracked plan.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Link("ChatGPT billing", destination: URL(string: "https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform")!)
                        Link("Claude billing", destination: URL(string: "https://support.claude.com/en/articles/8325618-paid-plan-billing-faqs")!)
                        Link("Google AI plans", destination: URL(string: "https://antigravity.google/docs/plans")!)
                    }.font(.caption)
                }.padding(.top, 8)
            }
        }
    }

    private func connectionRow(_ source: BillingConnection) -> some View {
        let report = billing.reports[source]
        let connected = billing.connected.contains(source)
        let loading = billing.busy.contains(source)
        let account = billing.accountConnections.contains(source)
        let status = loading ? "Checking…" : billing.issues[source] != nil && connected ? "Refresh failed" :
            account && report == nil ? "Signed in" : connected ? "Connected" : "Setup required"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.title).font(.callout.weight(.semibold))
                    Text(source.detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if connected {
                    Menu {
                        Button(source == .googleCloud ? "Manage billing connection…" : "Replace connection…") { connectionEditor = source }
                        Button("Disconnect…", role: .destructive) { disconnecting = source }
                    } label: {
                        Label("Manage \(source.title)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    }.fixedSize().disabled(loading)
                } else if source == .googleCloud {
                    Button("Connect Google", systemImage: "person.crop.circle") {
                        Task { await billing.signInWithGoogle() }
                    }
                    .disabled(loading || GoogleBillingOAuth.Client.registered == nil)
                } else {
                    Button("Connect…") { connectionEditor = source }
                        .accessibilityLabel("Connect \(source.title)").disabled(loading)
                }
            }
            if source == .googleCloud {
                let configured = GoogleBillingOAuth.Client.registered != nil
                if billing.googleAwaitingSignIn {
                    ProgressView("Complete Google sign-in in your browser").controlSize(.small)
                } else if account {
                    googleExportRows(status: status)
                } else if !connected && !configured {
                    metric("Google sign-in unavailable in this build", "Spending unavailable")
                }
                if let report {
                    metric("Custom billing table", reportValue(report))
                } else if !account && !billing.googleAwaitingSignIn && (connected || configured) {
                    metric(status, "Spending unavailable")
                }
            } else {
                metric(status, reportValue(report))
            }
            if let report {
                Text("Last fetched \(report.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
                if let coverage = report.coverage {
                    Text("Coverage \(coverage.start.formatted(.iso8601.year().month().day())) – \(coverage.end.formatted(.iso8601.year().month().day())) (UTC, end exclusive)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let report { dailyBreakdown(report) }
            if let issue = billing.issues[source] {
                Label(issue, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func reportValue(_ report: LiveBillingReport?) -> String {
        guard let report else { return "Spending unavailable" }
        let amounts = report.amounts(starting: billingDayStart, through: now)
        return amounts.isEmpty ? "No cost rows for this range" : money(amounts.map { ($0.key, $0.value) })
    }

    @ViewBuilder
    private func dailyBreakdown(_ report: LiveBillingReport) -> some View {
        let days = report.buckets.filter { $0.start >= (billingDayStart ?? .distantPast) && $0.end <= now }
        if !days.isEmpty {
            DisclosureGroup("Daily billing amounts (UTC)") {
                ForEach(days, id: \.start) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(day.start.formatted(.iso8601.year().month().day())).font(.caption.bold())
                        ForEach(day.amounts.keys.sorted(), id: \.self) { code in
                            if let amount = day.amounts[code] {
                                if let charge = day.chargesBeforeCredits?[code], let credit = day.credits?[code] {
                                    metric("Charges · " + code, charge.formatted(.number.precision(.fractionLength(0...6))))
                                    metric("Credits · " + code, credit.formatted(.number.precision(.fractionLength(0...6))))
                                }
                                metric("Reported total · " + code, amount.formatted(.number.precision(.fractionLength(0...18))))
                            }
                        }
                    }
                    Divider()
                }
            }
        }
    }

    private func googleExportRows(status: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(status).font(.caption.weight(.semibold))
            if let issue = billing.googleDiscoveryIssue {
                Label(issue, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
            } else if billing.googleAccounts?.isEmpty == true {
                Text("No accessible Cloud Billing accounts.").font(.caption).foregroundStyle(.secondary)
            } else if billing.busy.contains(.googleCloud) && billing.googleExports.isEmpty {
                ProgressView("Looking for Cloud Billing exports…").controlSize(.small)
            }
            ForEach(billing.googleExports) { export in
                VStack(alignment: .leading, spacing: 3) {
                    metric(export.account.displayName ?? export.account.name,
                           provider == nil ? reportValue(export.report) : "See All providers")
                    Text(export.status).font(.caption).foregroundStyle(.secondary)
                    if let report = export.report, provider == nil {
                        dailyBreakdown(report)
                        let fetched = report.fetchedAt.formatted(date: .abbreviated, time: .shortened)
                        Text("All Google Cloud services · Last fetched \(fetched)")
                            .font(.caption).foregroundStyle(.secondary)
                        if let coverage = report.coverage {
                            let first = coverage.start.formatted(.iso8601.year().month().day())
                            let last = coverage.end.addingTimeInterval(-86_400).formatted(.iso8601.year().month().day())
                            Text("Billing days with data \(first) – \(last) (UTC)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func subscriptionContent(_ ledger: BillingLedger) -> some View {
        section("Subscriptions") {
            HStack {
                Text("\(ledger.subscriptions.count.formatted()) tracked plans").foregroundStyle(.secondary)
                Spacer()
                Button("Add plan", systemImage: "plus") { editor = .plan(nil) }.disabled(isSaving)
            }
            if ledger.subscriptions.isEmpty {
                ContentUnavailableView {
                    Label("No tracked subscriptions", systemImage: "creditcard")
                } description: {
                    Text("Track a plan’s price and renewal, or check your connected billing sources.")
                } actions: {
                    Button("View billing connections") { sectionSelection = .connections }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { subscriptionTotals(ledger.subscriptions) }
                    VStack(alignment: .leading, spacing: 12) { subscriptionTotals(ledger.subscriptions) }
                }
                Text("Monthly share is calculated within each plan’s currency.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(sortedPlans(ledger.subscriptions)) { plan in
                    Divider()
                    HStack(alignment: .top, spacing: 12) {
                        if let agent = plan.provider { AgentGlyph(provider: agent) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(plan.name).font(.callout.weight(.semibold))
                            if let renewal = plan.renewal {
                                Text("\(renewal < Calendar.current.startOfDay(for: now) ? "Recorded renewal" : "Next renewal") \(renewal.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if let note = plan.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                            quotaUsage(for: plan)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(BillingAmount.format(plan.amount, currency: plan.currencyCode))
                                .fontWeight(.medium).monospacedDigit()
                            Text(plan.cadence.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                        Menu {
                            Button("Edit plan") { editor = .plan(plan) }
                            Button("Remove plan…", role: .destructive) { removal = .plan(plan.id) }
                        } label: {
                            Label("Manage \(plan.name)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                        }.fixedSize().disabled(isSaving)
                    }
                    let total = ledger.subscriptions.filter { $0.currencyCode == plan.currencyCode }.reduce(Decimal.zero) { $0 + $1.monthlyAmount }
                    if total > 0 {
                        let fraction = NSDecimalNumber(decimal: plan.monthlyAmount / total).doubleValue
                        ShareMeter(fraction: fraction, tint: plan.provider.map(palette.tint(for:)) ?? palette.accent)
                        Text(fraction.formatted(.percent.precision(.fractionLength(0...1))) + " of monthly " + plan.currencyCode + " commitments")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private func subscriptionTotals(_ plans: [TrackedSubscription]) -> some View {
        StatTile(title: "Monthly commitment", value: money(plans.map { ($0.currencyCode, $0.monthlyAmount) }),
                 detail: "Across tracked plans", symbol: "calendar", color: palette.accent)
        StatTile(title: "Annual commitment", value: money(plans.map { ($0.currencyCode, $0.annualAmount) }),
                 detail: "At current plan prices", symbol: "calendar.circle", color: palette.tint(for: .geminiCLI))
    }

    private func sortedPlans(_ plans: [TrackedSubscription]) -> [TrackedSubscription] {
        let today = Calendar.current.startOfDay(for: now)
        return plans.sorted {
            let left = $0.renewal.flatMap { $0 >= today ? $0 : nil } ?? .distantFuture
            let right = $1.renewal.flatMap { $0 >= today ? $0 : nil } ?? .distantFuture
            return (left, $0.name) < (right, $1.name)
        }
    }

    @ViewBuilder private func quotaUsage(for plan: TrackedSubscription) -> some View {
        if let provider = plan.provider, let quota = quotas.snapshot.quota(for: provider),
           let window = quota.windows.filter({ quota.remaining(for: $0, at: max(now, quotas.indicatorDate)) != nil })
               .min(by: { $0.remainingPercent < $1.remainingPercent }),
           let remaining = quota.remaining(for: window, at: max(now, quotas.indicatorDate)) {
            let used = (100 - remaining) / 100
            let percent = used.formatted(.percent.precision(.fractionLength(0...2)))
            Text("\(percent) quota used · \(window.title)")
                .font(.caption).foregroundStyle(.secondary)
            ProgressView(value: used).frame(maxWidth: 210)
                .accessibilityLabel("\(percent) quota used, \(window.title)")
        } else if plan.provider != nil {
            Text("Quota utilization unavailable").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func valueContent(_ ledger: BillingLedger) -> some View {
        section("Subscription value") {
            Text("Compares the plan price with the linked provider’s usage priced at standard API rates. The estimate represents hypothetical API usage value.")
                .font(.caption).foregroundStyle(.secondary)
            if ledger.subscriptions.isEmpty {
                Text("Add a plan and link a usage provider to see a comparison.").foregroundStyle(.secondary)
            }
            ForEach(sortedPlans(ledger.subscriptions)) { plan in
                Divider()
                subscriptionValue(plan, plans: ledger.subscriptions)
            }
        }
    }

    @ViewBuilder private func subscriptionValue(_ plan: TrackedSubscription, plans: [TrackedSubscription]) -> some View {
        let totals = finance?.totals(for: plan)
        let count = plans.filter { $0.provider == plan.provider }.count
        let multiple = totals.flatMap { FinanceUsage.valueMultiple(for: plan, totals: $0, plansForProvider: count) }
        Text(plan.name).font(.callout.weight(.semibold))
        metric("Subscription price · \(plan.cadence.rawValue)", BillingAmount.format(plan.amount, currency: plan.currencyCode))
        if let provider = plan.provider {
            let period = plan.cadence == .monthly ? "Trailing month" : "Trailing year"
            metric("Estimated API-equivalent value · \(provider.quotaName) · \(period)",
                   totals.map { BillingAmount.summary($0.estimatedCosts, requests: $0.requestCount) } ?? "Unavailable")
            if let totals, totals.requestCount > 0 {
                Text("\(totals.pricedRequests.formatted()) of \(totals.requestCount.formatted()) requests priced")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let multiple {
                let partial = totals.map { $0.pricedRequests < $0.requestCount } ?? false
                metric(partial ? "Estimated value relative to price · priced requests" : "Estimated value relative to price",
                       multiple.formatted(.number.precision(.fractionLength(2))) + "×")
            } else if plan.amount == 0 {
                Text("A free plan has no price to compare.").font(.caption).foregroundStyle(.secondary)
            } else if count > 1 {
                Text("Multiple plans share this provider’s usage.").font(.caption).foregroundStyle(.secondary)
            } else if let totals, !totals.estimatedCosts.isEmpty {
                Text("The comparison requires a single matching currency.").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Text("No linked usage provider").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func costContent(_ ledger: BillingLedger) -> some View {
        let charges = ledger.charges.filter { providers.contains($0.provider) && $0.date <= now && $0.date >= (start ?? .distantPast) }
        let snapshots = (ledger.apiBillingSnapshots ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return section("API credits and spending") {
            HStack {
                Spacer()
                Button("Add API balance", systemImage: "plus") {
                    snapshotEditor = APIBillingSnapshot(name: "", currencyCode: preferredCurrency,
                        promotionalCredits: nil, prepaidBalance: nil, spendingCap: nil, monthToDateSpending: nil,
                        autoReload: .unknown, observedAt: now, expiration: nil)
                }.disabled(isSaving)
                Button("Record charge") { editor = .charge(nil) }.disabled(isSaving)
            }
            if snapshots.isEmpty {
                Text("Add a manual billing snapshot from your provider’s console.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(snapshots) { snapshot in
                Divider()
                apiBalance(snapshot)
            }

            Divider()
            Text("Actual API spending").font(.callout.weight(.semibold))
            metric("Manually recorded API charges", manualTotal(charges.filter { $0.kind == .api }))
            ForEach(providers, id: \.self) { provider in
                if let period = usage.recordedUsage(for: provider, range: range), !period.actualCosts.isEmpty {
                    metric("\(provider.quotaName) · Recorded in usage", BillingAmount.summary(period.actualCosts, requests: period.requests))
                }
            }
            if provider == nil || provider == .codex {
                if let report = ledger.openAIReport, let first = report.first, let last = report.last {
                    let buckets = report.filter { $0.start >= (start ?? .distantPast) && $0.end <= now }
                    metric("OpenAI organization report · saved file", money(buckets.flatMap { $0.amounts.map { ($0.key, $0.value) } }))
                    Text("Imported coverage \(first.start.formatted(date: .abbreviated, time: .omitted)) – \(last.end.formatted(date: .abbreviated, time: .omitted)) (end exclusive). Totals include complete report buckets within the selected range.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button(ledger.openAIReport == nil ? "Import OpenAI cost report…" : "Replace OpenAI cost report…") { importing = true }
                    if ledger.openAIReport != nil {
                        Button("Remove report…") { removal = .report }
                    }
                }.disabled(isSaving)
            }
            metric("Actual subscription payments · manual", manualTotal(charges.filter { $0.kind == .subscription }))
            if !charges.isEmpty {
                DisclosureGroup("Recorded charges") {
                    ForEach(charges.sorted { $0.date > $1.date }) { charge in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(charge.provider.quotaName) · \(charge.kind.rawValue)")
                                Text(charge.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(BillingAmount.format(charge.amount, currency: charge.currencyCode)).monospacedDigit()
                            Button("Edit charge", systemImage: "pencil") { editor = .charge(charge) }.labelStyle(.iconOnly)
                            Button("Remove charge", systemImage: "trash") { removal = .charge(charge.id) }.labelStyle(.iconOnly)
                        }.disabled(isSaving)
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private func apiBalance(_ snapshot: APIBillingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(snapshot.name).font(.callout.weight(.semibold))
                if snapshot.prepaidBalance != nil { Text("Prepaid").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Menu {
                    Button("Edit balance") { snapshotEditor = snapshot }
                    Button("Remove balance…", role: .destructive) { removal = .balance(snapshot.id) }
                } label: {
                    Label("Manage \(snapshot.name)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }.fixedSize().disabled(isSaving)
            }
            Text("Manual snapshot · \(snapshot.observedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(.secondary)
            metric("Available promotional credits", snapshotAmount(snapshot.promotionalCredits, snapshot))
            metric("Prepaid balance", snapshotAmount(snapshot.prepaidBalance, snapshot))
            metric("Monthly spending cap", snapshotAmount(snapshot.spendingCap, snapshot))
            metric("Auto-reload", snapshot.autoReload.rawValue)
            metric("Reported month-to-date spending", snapshotAmount(snapshot.monthToDateSpending, snapshot))
            if let expiration = snapshot.expiration {
                metric(expiration < Calendar.current.startOfDay(for: now) ? "Credits expired" : "Credit expiration",
                       expiration.formatted(date: .abbreviated, time: .omitted))
            }
        }
    }

    private func snapshotAmount(_ amount: Decimal?, _ snapshot: APIBillingSnapshot) -> String {
        amount.map { BillingAmount.format($0, currency: snapshot.currencyCode) } ?? "Unavailable"
    }

    private var projectContent: some View {
        section("Project cost accounting") {
            Text("Estimated API-equivalent value · \(range.rawValue) · \(provider?.quotaName ?? "All providers")")
                .font(.caption).foregroundStyle(.secondary)
            if let finance {
                let rows = finance.projects.keys.sorted { left, right in
                    let leftValue = finance.projects[left]?.estimatedCosts["USD"]?.amount ?? 0
                    let rightValue = finance.projects[right]?.estimatedCosts["USD"]?.amount ?? 0
                    if leftValue != rightValue { return leftValue > rightValue }
                    return projectName(left, in: finance) < projectName(right, in: finance)
                }
                if rows.isEmpty { Text("No recorded project usage in this range.").foregroundStyle(.secondary) }
                ForEach(Array(rows.prefix(showAllProjects ? rows.count : 8))) { id in
                    if let totals = finance.projects[id] {
                        VStack(alignment: .leading, spacing: 3) {
                            metric(projectName(id, in: finance),
                                   BillingAmount.summary(totals.estimatedCosts, requests: totals.requestCount))
                            ForEach(totals.estimatedCosts.keys.sorted(), id: \.self) { currency in
                                if let part = totals.estimatedCosts[currency], let total = finance.selectedRange.estimatedCosts[currency], total.amount > 0 {
                                    let fraction = NSDecimalNumber(decimal: part.amount / total.amount).doubleValue
                                    ShareMeter(fraction: fraction, tint: palette.accent)
                                    Text(fraction.formatted(.percent.precision(.fractionLength(0...1))) + " of estimated " + currency + " value")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            if let tokens = totals.knownTokens {
                                Text("\(tokens.formatted()) recorded tokens · \(totals.pricedRequests.formatted()) of \(totals.requestCount.formatted()) requests priced")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if rows.count > 8 {
                    Button(showAllProjects ? "Show fewer projects" : "Show all projects") { showAllProjects.toggle() }
                }
                Divider()
                let total = finance.selectedRange
                highlight("Total estimated API-equivalent value",
                          BillingAmount.summary(total.estimatedCosts, requests: total.requestCount))
                Text("\(total.pricedRequests.formatted()) of \(total.requestCount.formatted()) requests priced · Rate catalog \(PricingCatalog.version)")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !reportIssue {
                ProgressView("Calculating project costs…")
            }
            if reportIssue {
                Button("Retry cost calculation") { Task { await loadFinance() } }
            }
        }
    }

    private func projectName(_ id: ProjectSelection, in finance: FinanceUsage) -> String {
        switch id {
        case .project(let id): finance.projectNames[id] ?? "Unknown project"
        case .unassigned: "Unassigned"
        }
    }

    private func highlight(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }

    private func loadFinance() async {
        let currentRange = range
        let currentProvider = provider
        let currentStart = start
        let date = now
        reportIssue = false
        do {
            let repository = try await SQLiteUsageRepository.open()
            let result = try await repository.financeUsage(starting: currentStart, through: date,
                                                           calendar: .current, provider: currentProvider)
            try Task.checkCancellation()
            guard range == currentRange, provider == currentProvider else { return }
            financeResult = (currentRange, currentProvider, result)
            reportIssue = false
        } catch {
            if !Task.isCancelled, range == currentRange, provider == currentProvider {
                financeResult = nil
                reportIssue = true
            }
        }
    }

    private var providerPicker: some View {
        AgentFilterMenu(provider: $provider)
    }

    private var rangePicker: some View { DashboardPeriodControl(selection: $range) }

    private var currencyPicker: some View {
        Picker("Preferred currency", selection: $preferredCurrency) {
            ForEach(BillingAmount.currencies, id: \.self) { Text($0).tag($0) }
        }.fixedSize()
        .help("Defaults new entries and orders totals. Recorded amounts retain their original currency.")
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashboardSurface()
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.accessibilityElement(children: .combine)
    }

    private func manualTotal(_ charges: [RecordedCharge]) -> String {
        money(charges.map { ($0.currencyCode, $0.amount) })
    }

    private func money(_ amounts: [(String, Decimal)]) -> String {
        var totals: [String: Decimal] = [:]
        for (currency, amount) in amounts {
            totals[currency, default: 0] += amount
        }
        guard !totals.isEmpty else { return "Unavailable" }
        let sorted = totals.keys.sorted { left, right in
            if left == preferredCurrency { return right != preferredCurrency }
            if right == preferredCurrency { return false }
            return left < right
        }
        return sorted.compactMap { code in
            totals[code].map { BillingAmount.format($0, currency: code) }
        }.joined(separator: " · ")
    }

    private func load() async {
        do {
            ledger = try await BillingLedgerStore.shared.load()
            issue = nil
        }
        catch { issue = "Couldn’t load the billing ledger." }
    }

    private func save(_ entry: BillingEditor) {
        perform {
            switch entry {
            case .plan(let plan?): try await BillingLedgerStore.shared.save(plan)
            case .charge(let charge?): try await BillingLedgerStore.shared.save(charge)
            default: throw BillingLedgerError.invalidEntry
            }
        }
    }

    private func remove(_ entry: BillingRemoval) {
        perform {
            switch entry {
            case .plan(let id): try await BillingLedgerStore.shared.removeSubscription(id)
            case .charge(let id): try await BillingLedgerStore.shared.removeCharge(id)
            case .balance(let id): try await BillingLedgerStore.shared.removeAPIBillingSnapshot(id)
            case .report: try await BillingLedgerStore.shared.removeOpenAIReport()
            }
        }
    }

    private func perform(failure: String = "Couldn’t save the billing change.",
                         _ operation: @escaping () async throws -> BillingLedger) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                ledger = try await operation()
                issue = nil
                editor = nil
                snapshotEditor = nil
            } catch {
                issue = failure
            }
        }
    }
}

private enum BillingRemoval {
    case plan(UUID)
    case charge(UUID)
    case balance(UUID)
    case report
}
