import SwiftUI
import UniformTypeIdentifiers

enum BillingEditor: Identifiable {
    case plan(TrackedSubscription?)
    case charge(RecordedCharge?)

    var id: String {
        switch self {
        case .plan(let plan): plan?.id.uuidString ?? "new-plan"
        case .charge(let charge): charge?.id.uuidString ?? "new-charge"
        }
    }
}

struct BillingEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: BillingEditor
    let isSaving: Bool
    let save: (BillingEditor) -> Void

    @State private var provider: ProviderID?
    @State private var name: String
    @State private var note: String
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
        _provider = State(initialValue: plan == nil ? charge?.provider : plan?.provider)
        _name = State(initialValue: plan?.name ?? "")
        _note = State(initialValue: plan?.note ?? "")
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
                    Text(isPlan ? "No linked provider" : "Select a provider").tag(nil as ProviderID?)
                    ForEach(ProviderID.allCases, id: \.self) { Text($0.quotaName).tag($0 as ProviderID?) }
                }
                if isPlan {
                    TextField("Plan name", text: $name)
                    TextField("Promotion or note (optional)", text: $note)
                }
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
            let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
            let plan = TrackedSubscription(id: existing?.id ?? UUID(), provider: provider,
                                           name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                           amount: decimal, currencyCode: currency, cadence: cadence,
                                           renewal: hasRenewal ? Calendar.current.startOfDay(for: date) : nil,
                                           note: trimmedNote.isEmpty ? nil : trimmedNote)
            return plan.isValid ? .plan(plan) : nil
        case .charge(let existing):
            guard let provider else { return nil }
            return .charge(RecordedCharge(id: existing?.id ?? UUID(), kind: kind, provider: provider,
                                          amount: decimal, currencyCode: currency, date: Calendar.current.startOfDay(for: date)))
        }
    }
}

struct APIBillingEditor: View {
    @Environment(\.dismiss) private var dismiss
    let snapshot: APIBillingSnapshot
    let isSaving: Bool
    let save: (APIBillingSnapshot) -> Void

    @State private var name: String
    @State private var currency: String
    @State private var promotionalCredits: String
    @State private var prepaidBalance: String
    @State private var spendingCap: String
    @State private var spending: String
    @State private var autoReload: APIBillingSnapshot.AutoReload
    @State private var observedAt: Date
    @State private var hasExpiration: Bool
    @State private var expiration: Date

    init(snapshot: APIBillingSnapshot, isSaving: Bool, save: @escaping (APIBillingSnapshot) -> Void) {
        self.snapshot = snapshot
        self.isSaving = isSaving
        self.save = save
        _name = State(initialValue: snapshot.name)
        _currency = State(initialValue: snapshot.currencyCode)
        _promotionalCredits = State(initialValue: Self.input(snapshot.promotionalCredits))
        _prepaidBalance = State(initialValue: Self.input(snapshot.prepaidBalance))
        _spendingCap = State(initialValue: Self.input(snapshot.spendingCap))
        _spending = State(initialValue: Self.input(snapshot.monthToDateSpending))
        _autoReload = State(initialValue: snapshot.autoReload)
        _observedAt = State(initialValue: snapshot.observedAt)
        _hasExpiration = State(initialValue: snapshot.expiration != nil)
        _expiration = State(initialValue: snapshot.expiration ?? .now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("API billing snapshot").font(.headline)
            Text("Enter the amounts from your billing console. Leave unknown fields blank.")
                .font(.caption).foregroundStyle(.secondary)
            Form {
                TextField("Account or API name", text: $name)
                Picker("Currency", selection: $currency) {
                    ForEach(BillingAmount.currencies, id: \.self) { Text($0).tag($0) }
                }
                TextField("Promotional credits", text: $promotionalCredits)
                TextField("Prepaid balance", text: $prepaidBalance)
                TextField("Monthly spending cap", text: $spendingCap)
                TextField("Month-to-date spending", text: $spending)
                Picker("Auto-reload", selection: $autoReload) {
                    ForEach(APIBillingSnapshot.AutoReload.allCases) { Text($0.rawValue).tag($0) }
                }
                DatePicker("Observed at", selection: $observedAt, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                Toggle("Track credit expiration", isOn: $hasExpiration)
                if hasExpiration { DatePicker("Expiration", selection: $expiration, displayedComponents: .date) }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { if let draft { save(draft) } }
                    .keyboardShortcut(.defaultAction).disabled(draft == nil || isSaving)
            }
        }.padding(24).frame(width: 490)
    }

    private var draft: APIBillingSnapshot? {
        let inputs = [promotionalCredits, prepaidBalance, spendingCap, spending]
        let values = inputs.map { try? Decimal($0, format: .number, lenient: false) }
        guard zip(inputs, values).allSatisfy({
            $0.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.1 != nil
        }) else { return nil }
        let result = APIBillingSnapshot(id: snapshot.id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            currencyCode: currency, promotionalCredits: values[0], prepaidBalance: values[1],
            spendingCap: values[2], monthToDateSpending: values[3], autoReload: autoReload, observedAt: observedAt,
            expiration: hasExpiration ? Calendar.current.startOfDay(for: expiration) : nil)
        return result.isValid ? result : nil
    }

    private static func input(_ amount: Decimal?) -> String {
        guard var amount else { return "" }
        return NSDecimalString(&amount, Locale.current)
    }
}

struct BillingConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let source: BillingConnection
    let billing: LiveBillingMonitor
    let onConnect: () -> Void
    @State private var input = ""
    @State private var choosingGoogleClient = false
    @State private var showCredential = false
    @State private var signingIn = false

    private var busy: Bool { billing.busy.contains(source) }
    private var credential: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect \(source.title)").font(.headline)
            Text(source.setup).foregroundStyle(.secondary)
            switch source {
            case .googleCloud:
                googleSetup
            case .anthropic:
                Button("Sign in to Claude Console", systemImage: "person.crop.circle") {
                    Task {
                        signingIn = true
                        if await billing.signInToClaudeConsole() { onConnect() }
                        signingIn = false
                    }
                }
                .buttonStyle(.borderedProminent).disabled(busy)
                Text("Sign-in opens your browser and requests organization admin access through Anthropic’s CLI. Tokenly uses it to read costs.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Use a billing API key", isExpanded: $showCredential) { keySetup }
            case .openAI:
                keySetup
                Text("ChatGPT sign-in provides your Codex plan. Organization costs require separate OpenAI API access.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if signingIn {
                ProgressView("Complete sign-in in your browser").controlSize(.small)
            }
            if let issue = billing.issues[source] {
                Label(issue, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Link("Billing setup guide", destination: source.docs).font(.caption)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 470)
        .fileImporter(isPresented: $choosingGoogleClient, allowedContentTypes: [.json]) { result in
            guard case .success(let file) = result else { return }
            Task {
                signingIn = true
                _ = await billing.signInWithGoogle(clientIDFile: file)
                signingIn = false
            }
        }
    }

    private var googleSetup: some View {
        VStack(alignment: .leading, spacing: 8) {
            let signedIn = billing.accountConnections.contains(.googleCloud)
            let registered = GoogleBillingOAuth.Client.registered != nil
            Button(signedIn ? "Sign in with another Google account…" : "Sign in with Google…",
                   systemImage: "person.crop.circle") {
                if registered {
                    Task {
                        signingIn = true
                        _ = await billing.signInWithGoogle()
                        signingIn = false
                    }
                } else {
                    choosingGoogleClient = true
                }
            }
            .buttonStyle(.borderedProminent).disabled(busy)
            Text("Tokenly requests read-only Cloud Billing and BigQuery access in your browser.")
                .font(.caption).foregroundStyle(.secondary)
            if !registered {
                Text("This build requires a Google Desktop OAuth client JSON file. Choose it locally to open Google sign-in.")
                    .font(.caption).foregroundStyle(.secondary)
                Link("Google OAuth clients", destination: URL(string: "https://console.cloud.google.com/auth/clients")!)
                    .font(.caption)
            }
            if let accounts = billing.googleAccounts {
                Text(accounts.isEmpty ? "No accessible Cloud Billing accounts" : "Cloud Billing accounts")
                    .font(.caption.weight(.semibold))
                if !accounts.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(accounts) { account in
                                Label(account.displayName ?? account.name, systemImage: account.open == true ? "checkmark.circle" : "minus.circle")
                                    .font(.caption)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 78)
                }
            } else if let issue = billing.googleDiscoveryIssue {
                Text(issue).font(.caption).foregroundStyle(.secondary)
            }
            if signedIn || billing.connected.contains(.googleCloud) {
                Divider().padding(.vertical, 3)
                googleTableSetup
            } else {
                DisclosureGroup("Use existing Google Cloud CLI credentials", isExpanded: $showCredential) {
                    googleTableSetup
                }
            }
        }
    }

    private var googleTableSetup: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Billing export table").font(.subheadline.weight(.semibold))
            TextField("project.dataset.table", text: $input).disabled(busy)
            Text("Use a table with date, currency, and net_cost columns.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Verify billing table") {
                let table = credential
                Task {
                    if await billing.attachGoogleTable(table) { onConnect() }
                }
            }.disabled(credential.isEmpty || busy)
        }
        .onAppear { input = billing.googleTable ?? "" }
    }

    private var keySetup: some View {
        VStack(alignment: .leading, spacing: 6) {
            SecureField("Billing API key", text: $input).disabled(busy)
            Text("Tokenly stores the key in macOS Keychain.")
                .font(.caption).foregroundStyle(.secondary)
            Button(busy && !signingIn ? "Checking…" : "Verify billing key") {
                let key = credential
                input = ""
                Task {
                    if await billing.connect(source, configuration: key) { onConnect() }
                }
            }.disabled(credential.isEmpty || busy)
        }
    }
}
