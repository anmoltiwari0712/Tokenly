import SwiftUI
import UniformTypeIdentifiers

struct BillingDashboard: View {
    let subscriptionsPage: Bool
    let usage: UsageOverviewModel
    let quotas: QuotaMonitor

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("billingCurrency") private var preferredCurrency = "USD"
    @State private var range: OverviewRange = .month
    @State private var provider: ProviderID?
    @State private var ledger: BillingLedger?
    @State private var editor: BillingEditor?
    @State private var removal: BillingEditor?
    @State private var importing = false
    @State private var confirmReportRemoval = false
    @State private var isSaving = false
    @State private var issue: String?

    private var palette: TokenlyPalette { TokenlyPalette(colorScheme: colorScheme) }
    private var providers: [ProviderID] { provider.map { [$0] } ?? ProviderID.allCases }
    private var now: Date { .now }
    private var start: Date? {
        guard range != .allTime else { return nil }
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1 - range.dayCount, to: calendar.startOfDay(for: now))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(subscriptionsPage ? "Tracked plans" : "Spending and usage value")
                        .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(subscriptionsPage ? "Add plan" : "Record charge", systemImage: "plus") {
                        editor = subscriptionsPage ? .plan(nil) : .charge(nil)
                    }.disabled(ledger == nil || isSaving)
                }
                if let issue {
                    Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                }
                if let ledger {
                    if subscriptionsPage {
                        subscriptionContent(ledger)
                    } else {
                        costContent(ledger)
                    }
                } else if issue == nil {
                    ProgressView("Loading billing records…")
                } else {
                    Button("Retry") { Task { await load() } }
                }
            }
            .frame(maxWidth: 1000, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(palette.background)
        .task { await load() }
        .sheet(item: $editor) { entry in
            BillingEditorSheet(entry: entry, preferredCurrency: preferredCurrency, isSaving: isSaving) { draft in
                save(draft)
            }
        }
        .confirmationDialog("Remove this record?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }
        ), presenting: removal) { entry in
            Button("Remove", role: .destructive) { remove(entry) }
        }
        .confirmationDialog("Remove the imported OpenAI report?", isPresented: $confirmReportRemoval) {
            Button("Remove report", role: .destructive) {
                perform { try await BillingLedgerStore.shared.removeOpenAIReport() }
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

    private func costContent(_ ledger: BillingLedger) -> some View {
        let charges = ledger.charges.filter { providers.contains($0.provider) && $0.date <= now && $0.date >= (start ?? .distantPast) }
        return VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack { providerPicker; rangePicker; currencyPicker }
                VStack(alignment: .leading, spacing: 8) { providerPicker; rangePicker; currencyPicker }
            }
            section("Estimated API-equivalent value") {
                ForEach(providers, id: \.self) { provider in
                    let period = usage.recordedUsage(for: provider, range: range)
                    VStack(alignment: .leading, spacing: 4) {
                        metric(provider.quotaName, period.map { BillingAmount.summary($0.estimatedCosts, requests: $0.requests) } ?? "Unavailable")
                        if let period, period.requests > 0 {
                            let priced = period.estimatedCosts.values.reduce(0) { $0 + $1.recordedRequests }
                            Text("\(priced.formatted()) of \(period.requests.formatted()) requests priced")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Catalog \(PricingCatalog.version) · Standard text-token rates. Cache-write duration is assumed when supplied. Tool and storage fees are excluded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            section("Actual API spending") {
                metric("Manually recorded charges", manualTotal(charges.filter { $0.kind == .api }))
                ForEach(providers, id: \.self) { provider in
                    if let period = usage.recordedUsage(for: provider, range: range), !period.actualCosts.isEmpty {
                        metric("\(provider.quotaName) · Recorded in usage", BillingAmount.summary(period.actualCosts, requests: period.requests))
                    }
                }
                if provider == nil || provider == .codex {
                    if let report = ledger.openAIReport, let first = report.first, let last = report.last {
                        let buckets = report.filter { $0.start >= (start ?? .distantPast) && $0.end <= now }
                        metric("OpenAI organization report", money(buckets.flatMap { $0.amounts.map { ($0.key, $0.value) } }))
                        Text("Imported coverage \(first.start.formatted(date: .abbreviated, time: .omitted)) – \(last.end.formatted(date: .abbreviated, time: .omitted)) (end exclusive). Totals include complete report buckets within the selected range.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button(ledger.openAIReport == nil ? "Import OpenAI cost report…" : "Replace OpenAI cost report…") { importing = true }
                        if ledger.openAIReport != nil {
                            Button("Remove report…") { confirmReportRemoval = true }
                        }
                    }.disabled(isSaving)
                }
            }
            section("Actual subscription payments") {
                metric("Manually recorded payments", manualTotal(charges.filter { $0.kind == .subscription }))
            }
            if !charges.isEmpty {
                section("Recorded charges") {
                    ForEach(charges.sorted { $0.date > $1.date }) { charge in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(charge.provider.quotaName) · \(charge.kind.rawValue)")
                                Text(charge.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(BillingAmount.format(charge.amount, currency: charge.currencyCode)).monospacedDigit()
                            Button("Edit", systemImage: "pencil") { editor = .charge(charge) }.labelStyle(.iconOnly)
                            Button("Remove", systemImage: "trash") { removal = .charge(charge) }.labelStyle(.iconOnly)
                        }.disabled(isSaving)
                    }
                }
            }
        }
    }

    private func subscriptionContent(_ ledger: BillingLedger) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            currencyPicker
            if ledger.subscriptions.isEmpty {
                ContentUnavailableView("No tracked plans", systemImage: "calendar",
                                       description: Text("Add a plan price and renewal date to track it here."))
            }
            ForEach(ledger.subscriptions.sorted {
                ($0.renewal ?? .distantFuture, $0.name) < ($1.renewal ?? .distantFuture, $1.name)
            }) { plan in
                section(plan.name) {
                    metric("\(plan.provider.quotaName) · \(plan.cadence.rawValue)",
                           BillingAmount.format(plan.amount, currency: plan.currencyCode))
                    if let renewal = plan.renewal {
                        metric(renewal < Calendar.current.startOfDay(for: now) ? "Recorded renewal date" : "Next renewal",
                               renewal.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let quota = quotas.snapshot.quota(for: plan.provider) {
                        ForEach(quota.windows) { window in
                            if quota.remaining(for: window, at: now) != nil {
                                metric(window.title, "\(window.percentLabel) remaining")
                            }
                        }
                    }
                    if let period = usage.recordedUsage(for: plan.provider, range: .month),
                       !period.estimatedCosts.isEmpty {
                        metric("Provider API-equivalent value · 30 days",
                               BillingAmount.summary(period.estimatedCosts, requests: period.requests))
                    }
                    HStack {
                        Button("Edit plan") { editor = .plan(plan) }
                        Button("Remove plan…") { removal = .plan(plan) }
                    }.disabled(isSaving)
                }
            }
        }
    }

    private var providerPicker: some View {
        Picker("Provider", selection: $provider) {
            Text("All providers").tag(nil as ProviderID?)
            ForEach(ProviderID.allCases, id: \.self) { Text($0.quotaName).tag($0 as ProviderID?) }
        }.fixedSize()
    }

    private var rangePicker: some View {
        Picker("Date range", selection: $range) {
            ForEach(OverviewRange.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
    }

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
        .background(palette.secondarySurface, in: RoundedRectangle(cornerRadius: 12))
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
        do { ledger = try await BillingLedgerStore.shared.load() }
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

    private func remove(_ entry: BillingEditor) {
        perform {
            switch entry {
            case .plan(let plan?): try await BillingLedgerStore.shared.removeSubscription(plan.id)
            case .charge(let charge?): try await BillingLedgerStore.shared.removeCharge(charge.id)
            default: throw BillingLedgerError.invalidEntry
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
            } catch {
                issue = failure
            }
        }
    }
}

private enum BillingEditor: Identifiable {
    case plan(TrackedSubscription?)
    case charge(RecordedCharge?)

    var id: String {
        switch self {
        case .plan(let plan): plan?.id.uuidString ?? "new-plan"
        case .charge(let charge): charge?.id.uuidString ?? "new-charge"
        }
    }
}

private struct BillingEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: BillingEditor
    let isSaving: Bool
    let save: (BillingEditor) -> Void

    @State private var provider: ProviderID
    @State private var name: String
    @State private var amount: String
    @State private var currency: String
    @State private var cadence: BillingCadence
    @State private var kind: RecordedCharge.Kind
    @State private var date: Date
    @State private var hasRenewal: Bool

    init(entry: BillingEditor, preferredCurrency: String, isSaving: Bool, save: @escaping (BillingEditor) -> Void) {
        self.entry = entry
        self.isSaving = isSaving
        self.save = save
        let plan: TrackedSubscription?
        let charge: RecordedCharge?
        switch entry {
        case .plan(let value): plan = value; charge = nil
        case .charge(let value): plan = nil; charge = value
        }
        _provider = State(initialValue: plan?.provider ?? charge?.provider ?? .codex)
        _name = State(initialValue: plan?.name ?? "")
        let savedAmount = plan?.amount ?? charge?.amount
        _amount = State(initialValue: savedAmount.map { value in
            var value = value
            return NSDecimalString(&value, Locale.current)
        } ?? "")
        _currency = State(initialValue: plan?.currencyCode ?? charge?.currencyCode ?? preferredCurrency)
        _cadence = State(initialValue: plan?.cadence ?? .monthly)
        _kind = State(initialValue: charge?.kind ?? .api)
        _date = State(initialValue: plan?.renewal ?? charge?.date ?? .now)
        _hasRenewal = State(initialValue: plan?.renewal != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isPlan ? "Subscription plan" : "Actual charge").font(.headline)
            Form {
                Picker("Provider", selection: $provider) {
                    ForEach(ProviderID.allCases, id: \.self) { Text($0.quotaName).tag($0) }
                }
                if isPlan { TextField("Plan name", text: $name) }
                TextField("Amount", text: $amount)
                Picker("Currency", selection: $currency) {
                    ForEach(BillingAmount.currencies, id: \.self) { Text($0).tag($0) }
                }
                if isPlan {
                    Picker("Billing cycle", selection: $cadence) {
                        ForEach(BillingCadence.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Track renewal date", isOn: $hasRenewal)
                    if hasRenewal { DatePicker("Renewal", selection: $date, displayedComponents: .date) }
                } else {
                    Picker("Charge type", selection: $kind) {
                        ForEach(RecordedCharge.Kind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    DatePicker("Payment date", selection: $date, in: ...Date.now, displayedComponents: .date)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { if let draft { save(draft) } }
                    .keyboardShortcut(.defaultAction).disabled(draft == nil || isSaving)
            }
        }
        .padding(24).frame(width: 390)
    }

    private var isPlan: Bool {
        if case .plan = entry { return true }
        return false
    }

    private var draft: BillingEditor? {
        guard let decimal = try? Decimal(amount, format: .number, lenient: false),
              BillingAmount.isValid(decimal, currency: currency) else { return nil }
        switch entry {
        case .plan(let existing):
            let plan = TrackedSubscription(id: existing?.id ?? UUID(), provider: provider,
                                           name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                           amount: decimal, currencyCode: currency, cadence: cadence,
                                           renewal: hasRenewal ? Calendar.current.startOfDay(for: date) : nil)
            return plan.isValid ? .plan(plan) : nil
        case .charge(let existing):
            return .charge(RecordedCharge(id: existing?.id ?? UUID(), kind: kind, provider: provider,
                                          amount: decimal, currencyCode: currency, date: Calendar.current.startOfDay(for: date)))
        }
    }
}
