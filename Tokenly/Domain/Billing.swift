import Foundation

enum BillingCadence: String, Codable, CaseIterable, Identifiable, Sendable {
    case monthly = "Monthly"
    case yearly = "Yearly"

    var id: Self { self }

    var months: Int { self == .monthly ? 1 : 12 }
}

struct TrackedSubscription: Codable, Identifiable, Sendable {
    var id = UUID()
    let provider: ProviderID?
    let name: String
    let amount: Decimal
    let currencyCode: String
    let cadence: BillingCadence
    let renewal: Date?
    var note: String? = nil

    var annualAmount: Decimal { amount * Decimal(12 / cadence.months) }
    var monthlyAmount: Decimal { amount / Decimal(cadence.months) }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && name.count <= 100 && BillingAmount.isValid(amount, currency: currencyCode)
            && (renewal?.timeIntervalSinceReferenceDate.isFinite ?? true)
            && (note?.count ?? 0) <= 120
    }
}

struct APIBillingSnapshot: Codable, Identifiable, Sendable {
    enum AutoReload: String, Codable, CaseIterable, Identifiable, Sendable {
        case unknown = "Unknown"
        case on = "On"
        case off = "Off"

        var id: Self { self }
    }

    var id = UUID()
    let name: String
    let currencyCode: String
    let promotionalCredits: Decimal?
    let prepaidBalance: Decimal?
    let spendingCap: Decimal?
    let monthToDateSpending: Decimal?
    let autoReload: AutoReload
    let observedAt: Date
    let expiration: Date?

    var isValid: Bool {
        let amounts = [promotionalCredits, prepaidBalance, spendingCap, monthToDateSpending].compactMap { $0 }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 100
            && BillingAmount.currencies.contains(currencyCode)
            && amounts.allSatisfy { BillingAmount.isValid($0, currency: currencyCode) }
            && observedAt.timeIntervalSinceReferenceDate.isFinite
            && (expiration?.timeIntervalSinceReferenceDate.isFinite ?? true)
            && (!amounts.isEmpty || autoReload != .unknown || expiration != nil)
    }
}

struct RecordedCharge: Codable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case api = "API charge"
        case subscription = "Subscription payment"

        var id: Self { self }
    }

    var id = UUID()
    let kind: Kind
    let provider: ProviderID
    let amount: Decimal
    let currencyCode: String
    let date: Date

    var isValid: Bool {
        BillingAmount.isValid(amount, currency: currencyCode) && date.timeIntervalSinceReferenceDate.isFinite
    }
}

enum BillingAmount {
    static let currencies = Locale.Currency.isoCurrencies.map(\.identifier).sorted()

    static func isValid(_ amount: Decimal, currency: String) -> Bool {
        currencies.contains(currency) && !amount.isNaN && (0...1_000_000_000).contains(amount)
    }

    static func format(_ amount: Decimal, currency: String) -> String {
        // Retain visibility into small nonzero estimates and charges.
        let cent = Decimal(1) / 100
        if amount > 0 && amount < cent { return "< 0.01 \(currency)" }
        if amount < 0 && amount > -cent { return "> −0.01 \(currency)" }
        return amount.formatted(.number.precision(.fractionLength(2...4))) + " " + currency
    }

    static func summary(_ amounts: [String: CurrencyTotal], requests: Int) -> String {
        guard !amounts.isEmpty else { return "Unavailable" }
        return amounts.keys.sorted().compactMap { currency in
            amounts[currency].map { total in
                format(total.amount, currency: currency) + (total.recordedRequests == requests ? "" : " (partial)")
            }
        }.joined(separator: " · ")
    }
}
