import Foundation

enum BillingLedgerError: Error {
    case invalidEntry
}

struct BillingLedger: Codable, Sendable {
    var subscriptions: [TrackedSubscription] = []
    var charges: [RecordedCharge] = []
    var openAIReport: [ImportedAPICost]?
    var apiBillingSnapshots: [APIBillingSnapshot]?
}

actor BillingLedgerStore {
    static let shared = BillingLedgerStore()

    private let file: URL?

    init(file: URL? = nil) { self.file = file }

    func load() throws -> BillingLedger {
        let target = try location()
        do {
            return try JSONDecoder().decode(BillingLedger.self, from: Data(contentsOf: target))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return BillingLedger()
        }
    }

    func save(_ subscription: TrackedSubscription) throws -> BillingLedger {
        guard subscription.isValid else { throw BillingLedgerError.invalidEntry }
        var ledger = try load()
        ledger.subscriptions.removeAll { $0.id == subscription.id }
        ledger.subscriptions.append(subscription)
        try write(ledger)
        return ledger
    }

    func save(_ charge: RecordedCharge) throws -> BillingLedger {
        guard charge.isValid else { throw BillingLedgerError.invalidEntry }
        var ledger = try load()
        ledger.charges.removeAll { $0.id == charge.id }
        ledger.charges.append(charge)
        try write(ledger)
        return ledger
    }

    func removeSubscription(_ id: UUID) throws -> BillingLedger {
        var ledger = try load()
        ledger.subscriptions.removeAll { $0.id == id }
        try write(ledger)
        return ledger
    }

    func removeCharge(_ id: UUID) throws -> BillingLedger {
        var ledger = try load()
        ledger.charges.removeAll { $0.id == id }
        try write(ledger)
        return ledger
    }

    func save(_ snapshot: APIBillingSnapshot) throws -> BillingLedger {
        guard snapshot.isValid, snapshot.observedAt <= .now else { throw BillingLedgerError.invalidEntry }
        var ledger = try load()
        var snapshots = ledger.apiBillingSnapshots ?? []
        snapshots.removeAll { $0.id == snapshot.id }
        snapshots.append(snapshot)
        ledger.apiBillingSnapshots = snapshots
        try write(ledger)
        return ledger
    }

    func removeAPIBillingSnapshot(_ id: UUID) throws -> BillingLedger {
        var ledger = try load()
        ledger.apiBillingSnapshots?.removeAll { $0.id == id }
        try write(ledger)
        return ledger
    }

    func importOpenAIReport(_ file: URL) throws -> BillingLedger {
        let accessed = file.startAccessingSecurityScopedResource()
        defer { if accessed { file.stopAccessingSecurityScopedResource() } }
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        let limit = 4 * 1024 * 1024
        guard let data = try reader.read(upToCount: limit + 1), data.count <= limit else {
            throw CocoaError(.fileReadTooLarge)
        }
        let report = try OpenAICostReport.decode(data)
        var ledger = try load()
        ledger.openAIReport = report
        try write(ledger)
        return ledger
    }

    func removeOpenAIReport() throws -> BillingLedger {
        var ledger = try load()
        ledger.openAIReport = nil
        try write(ledger)
        return ledger
    }

    private func write(_ ledger: BillingLedger) throws {
        let target = try location()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(ledger).write(to: target, options: .atomic)
    }

    private func location() throws -> URL {
        if let file { return file }
        return try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
            .appendingPathComponent("Tokenly/billing-ledger.json")
    }
}

struct ImportedAPICost: Codable, Sendable {
    let start: Date
    let end: Date
    let amounts: [String: Decimal]
    var chargesBeforeCredits: [String: Decimal]?
    var credits: [String: Decimal]?
}

enum OpenAICostReport {
    struct Page: Decodable {
        let object: String
        let has_more: Bool
        let next_page: String?
        let data: [Bucket]
    }

    struct Bucket: Decodable {
        let object: String
        let start_time: Int64
        let end_time: Int64
        let results: [Result]
    }

    struct Result: Decodable {
        let object: String
        let amount: Amount
    }

    struct Amount: Decodable {
        let value: Decimal
        let currency: String
    }

    static func decode(_ bytes: Data) throws -> [ImportedAPICost] {
        let error = CocoaError(.fileReadCorruptFile)
        let page = try JSONDecoder().decode(Page.self, from: bytes)
        guard page.object == "page", !page.has_more, !page.data.isEmpty else { throw error }
        return try normalize(page.data)
    }

    static func normalize(_ buckets: [Bucket]) throws -> [ImportedAPICost] {
        let error = CocoaError(.fileReadCorruptFile)
        var previousEnd: Int64 = 0
        return try buckets.sorted { $0.start_time < $1.start_time }.map { bucket in
            guard bucket.object == "bucket", bucket.start_time > 0, bucket.start_time >= previousEnd,
                  bucket.end_time > bucket.start_time, bucket.end_time <= 32_503_680_000 else { throw error }
            previousEnd = bucket.end_time
            var amounts: [String: Decimal] = [:]
            for result in bucket.results {
                let currency = result.amount.currency.uppercased()
                var amount = result.amount.value
                guard result.object == "organization.costs.result",
                      BillingAmount.isValid(abs(amount), currency: currency) else { throw error }
                var previous = amounts[currency, default: 0]
                var total = Decimal.zero
                guard NSDecimalAdd(&total, &previous, &amount, .plain) == .noError else { throw error }
                amounts[currency] = total
            }
            return ImportedAPICost(start: Date(timeIntervalSince1970: Double(bucket.start_time)),
                                   end: Date(timeIntervalSince1970: Double(bucket.end_time)), amounts: amounts)
        }
    }
}
