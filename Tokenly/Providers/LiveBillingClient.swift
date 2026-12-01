import Foundation
import Security

enum BillingConnection: String, CaseIterable, Identifiable, Sendable {
    case openAI, anthropic, googleCloud

    var id: Self { self }

    var title: String {
        switch self {
        case .openAI: "OpenAI API"
        case .anthropic: "Claude Console"
        case .googleCloud: "Google Cloud"
        }
    }

    var detail: String {
        switch self {
        case .openAI: "Organization Costs API"
        case .anthropic: "Organization analytics · before credits"
        case .googleCloud: "Billing export table · net cost"
        }
    }

    var setup: String {
        switch self {
        case .openAI: "Enter an organization Admin API key for OpenAI’s Costs API."
        case .anthropic: "Sign in with a Claude Console organization admin account, or use an authorized billing API key."
        case .googleCloud: "Connect your Google account to find its Cloud Billing accounts and existing BigQuery billing exports."
        }
    }

    var docs: URL {
        switch self {
        case .openAI: URL(string: "https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs")!
        case .anthropic: URL(string: "https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api")!
        case .googleCloud: URL(string: "https://docs.cloud.google.com/billing/docs/how-to/export-data-bigquery")!
        }
    }

    func matches(_ provider: ProviderID?) -> Bool {
        guard let provider else { return true }
        switch self {
        case .openAI: return provider == .codex
        case .anthropic: return provider == .claudeCode
        case .googleCloud: return provider == .antigravity || provider == .geminiCLI
        }
    }
}

struct LiveBillingReport: Sendable {
    let fetchedAt: Date
    let coverage: DateInterval?
    let buckets: [ImportedAPICost]

    func amounts(starting date: Date?, through end: Date) -> [String: Decimal] {
        var values: [String: Decimal] = [:]
        for bucket in buckets where bucket.start >= (date ?? .distantPast) && bucket.end <= end {
            for (currency, amount) in bucket.amounts { values[currency, default: 0] += amount }
        }
        return values
    }
}

enum LiveBillingError: LocalizedError {
    case unauthorized, unavailable, invalidReport, tooManyPages, invalidTable, googleCLI, keychain

    var errorDescription: String? {
        switch self {
        case .unauthorized: "Access denied. Check the billing credential or table permissions."
        case .unavailable: "The provider’s billing service couldn’t be reached."
        case .invalidReport: "The provider returned an unsupported billing report."
        case .tooManyPages: "This billing source returned too many rows or pages."
        case .invalidTable: "Use a project.dataset.table identifier and a table with date, currency, and net_cost columns."
        case .googleCLI: "Google Cloud CLI and an active Application Default Credentials session are required."
        case .keychain: "Tokenly couldn’t access the saved billing connection in Keychain."
        }
    }
}

enum SavedBillingConnection: Codable, Sendable {
    case legacy(String)
    case google(GoogleBillingOAuth.Session)
    case claude(ClaudeBillingSession)

    private static let prefix = "tokenly-billing-v1:"

    init(stored: String) throws {
        guard stored.hasPrefix(Self.prefix) else {
            self = .legacy(stored)
            return
        }
        guard let data = Data(base64Encoded: String(stored.dropFirst(Self.prefix.count))) else {
            throw LiveBillingError.keychain
        }
        self = try JSONDecoder().decode(Self.self, from: data)
    }

    func storedValue() throws -> String {
        if case .legacy(let input) = self { return input }
        return Self.prefix + (try JSONEncoder().encode(self)).base64EncodedString()
    }
}

actor BillingConnectionStore {
    func read(_ source: BillingConnection) throws -> String? {
        var query = attributes(source)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecItemNotFound: return nil
        case errSecSuccess:
            guard let data = result as? Data, let text = String(data: data, encoding: .utf8) else {
                throw LiveBillingError.keychain
            }
            return text
        default: throw LiveBillingError.keychain
        }
    }

    func save(_ value: String, for source: BillingConnection) throws {
        let query = attributes(source)
        let data = Data(value.utf8)
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw LiveBillingError.keychain }
        } else if status != errSecSuccess {
            throw LiveBillingError.keychain
        }
    }

    func remove(_ source: BillingConnection) throws {
        let status = SecItemDelete(attributes(source) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw LiveBillingError.keychain }
    }

    private func attributes(_ source: BillingConnection) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: source.rawValue,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "com.tokenly.app") + ".billing"]
    }
}

struct LiveBillingClient: Sendable {
    let readResponse: @Sendable (URLRequest, Int) async throws -> Data

    init(readResponse: @escaping @Sendable (URLRequest, Int) async throws -> Data = {
        try await Self.response(to: $0, maxBytes: $1)
    }) {
        self.readResponse = readResponse
    }

    func fetch(_ source: BillingConnection, configuration: String, bearer: Bool = false, at now: Date = .now) async throws -> LiveBillingReport {
        if source == .googleCloud { return try await google(configuration, now: now) }
        // Use the last 30 complete UTC days. Avoid treating an unfinished billing day as a final charge.
        let end = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 / 86_400) * 86_400)
        let start = end.addingTimeInterval(-30 * 86_400)
        let buckets: [ImportedAPICost]
        switch source {
        case .openAI: buckets = try await openAI(configuration, start: start, end: end)
        case .anthropic: buckets = try await anthropic(configuration, bearer: bearer, start: start, end: end)
        case .googleCloud: throw LiveBillingError.invalidTable
        }
        guard buckets.allSatisfy({ bucket in
            bucket.start >= start && bucket.end <= end &&
                bucket.start.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) == 0 &&
                bucket.end.timeIntervalSince(bucket.start) == 86_400
        }) else { throw LiveBillingError.invalidReport }
        return LiveBillingReport(fetchedAt: now, coverage: DateInterval(start: start, end: end), buckets: buckets)
    }

    private func openAI(_ key: String, start: Date, end: Date) async throws -> [ImportedAPICost] {
        let query = ["start_time": String(Int64(start.timeIntervalSince1970)),
                     "end_time": String(Int64(end.timeIntervalSince1970)), "bucket_width": "1d", "limit": "30"]
        var buckets: [OpenAICostReport.Bucket] = []
        try await pages { cursor in
            let page: OpenAICostReport.Page = try await get("https://api.openai.com/v1/organization/costs",
                query: adding(cursor, as: "page", to: query), headers: ["Authorization": "Bearer " + key])
            guard page.object == "page" else { throw LiveBillingError.invalidReport }
            buckets += page.data
            return try next(page.next_page, more: page.has_more)
        }
        return try OpenAICostReport.normalize(buckets)
    }

    struct AnthropicPage: Decodable {
        struct Row: Decodable {
            struct Cost: Decodable { let amount: String; let currency: String }
            let starting_at: String
            let ending_at: String
            let cost: Cost
        }
        let data: [Row]
        let has_more: Bool
        let next_page: String?
    }

    static func normalizeAnthropic(_ rows: [AnthropicPage.Row]) throws -> [ImportedAPICost] {
        let buckets = try rows.map { row in
            guard let start = HistoricalJSONLImport.timestamp(row.starting_at),
                  let end = HistoricalJSONLImport.timestamp(row.ending_at), end > start,
                  end.timeIntervalSince(start) <= 86_400,
                  row.cost.currency.uppercased() == "USD",
                  let cents = decimal(row.cost.amount) else { throw LiveBillingError.invalidReport }
            return ImportedAPICost(start: start, end: end, amounts: ["USD": cents / 100])
        }.sorted { $0.start < $1.start }
        guard zip(buckets, buckets.dropFirst()).allSatisfy({ $0.0.end <= $0.1.start }) else {
            throw LiveBillingError.invalidReport
        }
        return buckets
    }

    private func anthropic(_ key: String, bearer: Bool, start: Date, end: Date) async throws -> [ImportedAPICost] {
        let query = ["starting_at": start.ISO8601Format(), "ending_at": end.ISO8601Format(),
                     "time_bucket_width": "1d", "limit": "30"]
        var headers = ["anthropic-version": "2026-10-21", "anthropic-beta": "analytics-usage-cost-2026-08-24"]
        if bearer { headers["Authorization"] = "Bearer " + key }
        else { headers["x-api-key"] = key }
        var rows: [AnthropicPage.Row] = []
        try await pages { cursor in
            let page: AnthropicPage = try await get("https://api.anthropic.com/v1/organizations/analytics/cost",
                query: adding(cursor, as: "page", to: query), headers: headers)
            rows += page.data
            return try next(page.next_page, more: page.has_more)
        }
        return try Self.normalizeAnthropic(rows)
    }

    struct GoogleSchema: Decodable {
        struct Schema: Decodable {
            struct Field: Decodable {
                let name: String
                let type: String
                let mode: String?
                let fields: [Field]?
            }
            let fields: [Field]
        }
        let schema: Schema
        let type: String
        let numRows: String?
    }

    struct GooglePage: Decodable {
        struct Row: Decodable {
            struct Cell: Decodable { let v: String? }
            let f: [Cell]
        }
        let rows: [Row]?
        let pageToken: String?
    }

    static func googleTable(_ config: String) throws -> String {
        let parts = config.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, validGoogleProject(String(parts[0])),
              parts.dropFirst().allSatisfy({ validGoogleTablePart(String($0)) }) else {
            throw LiveBillingError.invalidTable
        }
        return "https://bigquery.googleapis.com/bigquery/v2/projects/\(parts[0])/datasets/\(parts[1])/tables/\(parts[2])"
    }

    static func validGoogleProject(_ project: String) -> Bool {
        project.range(of: #"^[a-z][a-z0-9-]{3,62}$"#, options: .regularExpression) != nil
    }

    static func validGoogleTablePart(_ part: String) -> Bool {
        part.range(of: #"^[A-Za-z0-9_]{1,128}$"#, options: .regularExpression) != nil
    }

    static func normalizeGoogle(_ rows: [GooglePage.Row], columns: [String]) throws -> [ImportedAPICost] {
        let indices = ["date", "currency", "net_cost"].compactMap { columns.firstIndex(of: $0) }
        guard columns.count == 3, indices.count == 3 else { throw LiveBillingError.invalidTable }
        var daily: [Date: [String: Decimal]] = [:]
        for row in rows {
            guard row.f.count == columns.count, let date = row.f[indices[0]].v,
                  date.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
                  let start = HistoricalJSONLImport.timestamp(date + "T00:00:00Z"),
                  let currency = row.f[indices[1]].v?.uppercased(), BillingAmount.currencies.contains(currency),
                  let raw = row.f[indices[2]].v, let amount = decimal(raw),
                  daily[start]?[currency] == nil else { throw LiveBillingError.invalidReport }
            daily[start, default: [:]][currency] = amount
        }
        return daily.keys.sorted().map {
            ImportedAPICost(start: $0, end: $0.addingTimeInterval(86_400), amounts: daily[$0] ?? [:])
        }
    }

    struct GoogleBillingAccount: Decodable, Identifiable, Sendable {
        let name: String
        let displayName: String?
        let open: Bool?

        var id: String { name }
    }

    func googleAccounts(token: String) async throws -> [GoogleBillingAccount] {
        struct Page: Decodable {
            let billingAccounts: [GoogleBillingAccount]?
            let nextPageToken: String?
        }
        var accounts: [GoogleBillingAccount] = []
        try await pages { cursor in
            let page: Page = try await get("https://cloudbilling.googleapis.com/v1/billingAccounts",
                query: adding(cursor, as: "pageToken", to: [
                    "pageSize": "100", "fields": "billingAccounts(name,displayName,open),nextPageToken"
                ]), headers: ["Authorization": "Bearer " + token])
            accounts += page.billingAccounts ?? []
            return page.nextPageToken
        }
        return accounts
    }

    private func google(_ configuration: String, now: Date) async throws -> LiveBillingReport {
        let token = try await Task.detached(priority: .utility) {
            guard let cli = AntigravityQuotaClient.findExecutable("gcloud"),
                  let bytes = try? AntigravityQuotaClient.execute(cli, ["auth", "application-default", "print-access-token", "--quiet"],
                      directory: FileManager.default.homeDirectoryForCurrentUser, timeout: 20),
                  let result = String(data: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !result.isEmpty, result.count <= 4096, result.allSatisfy({ !$0.isWhitespace && $0.isASCII }) else {
                throw LiveBillingError.googleCLI
            }
            return result
        }.value
        return try await googleTableReport(configuration, token: token, now: now)
    }

    func googleTableReport(_ configuration: String, token: String, now: Date = .now) async throws -> LiveBillingReport {
        let table = try Self.googleTable(configuration)
        let headers = ["Authorization": "Bearer " + token]
        let schema: GoogleSchema = try await get(table, query: ["fields": "type,schema(fields(name,type,mode))"], headers: headers)
        let expected = ["date": "DATE", "currency": "STRING", "net_cost": "NUMERIC"]
        let fields = schema.schema.fields
        guard schema.type == "TABLE", fields.count == expected.count, fields.allSatisfy({
            expected[$0.name] == $0.type && $0.mode != "REPEATED"
        }) else { throw LiveBillingError.invalidTable }
        var rows: [GooglePage.Row] = []
        try await pages { cursor in
            let page: GooglePage = try await get(table + "/data",
                query: adding(cursor, as: "pageToken", to: ["maxResults": "1000"]), headers: headers)
            rows += page.rows ?? []
            return page.pageToken
        }
        let buckets = try Self.normalizeGoogle(rows, columns: fields.map(\.name))
        let coverage = buckets.first.flatMap { first in buckets.last.map { DateInterval(start: first.start, end: $0.end) } }
        return LiveBillingReport(fetchedAt: now, coverage: coverage, buckets: buckets)
    }

    private static func decimal(_ raw: String) -> Decimal? {
        guard raw.count <= 45, raw.range(of: #"^-?[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let amount = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")),
              !amount.isNaN, abs(amount) <= 100_000_000_000 else { return nil }
        return amount
    }

    func pages(limit: Int = 12, _ read: (String?) async throws -> String?) async throws {
        var cursor: String?
        var seen = Set<String>()
        for _ in 0..<limit {
            try Task.checkCancellation()
            guard let next = try await read(cursor) else { return }
            guard !next.isEmpty, next.count <= 4096, seen.insert(next).inserted else { throw LiveBillingError.invalidReport }
            cursor = next
        }
        throw LiveBillingError.tooManyPages
    }

    private func next(_ cursor: String?, more: Bool) throws -> String? {
        if !more { return nil }
        guard let cursor else { throw LiveBillingError.invalidReport }
        return cursor
    }

    func adding(_ cursor: String?, as name: String, to query: [String: String]) -> [String: String] {
        var result = query
        result[name] = cursor
        return result
    }

    func get<Value: Decodable>(_ endpoint: String, query: [String: String],
                                       headers: [String: String]) async throws -> Value {
        var components = URLComponents(string: endpoint)!
        components.queryItems = query.sorted { $0.key < $1.key }.map(URLQueryItem.init)
        guard let url = components.url else { throw LiveBillingError.invalidReport }
        var request = URLRequest(url: url, timeoutInterval: 20)
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data = try await readResponse(request, 2 * 1024 * 1024)
        do { return try JSONDecoder().decode(Value.self, from: data) }
        catch { throw LiveBillingError.invalidReport }
    }

    static func response(to request: URLRequest, maxBytes: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 25
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: NoBillingRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            try Task.checkCancellation()
            throw LiveBillingError.unavailable
        }
        guard let response = response as? HTTPURLResponse else { throw LiveBillingError.unavailable }
        if [401, 403].contains(response.statusCode) { throw LiveBillingError.unauthorized }
        guard response.statusCode == 200 else { throw LiveBillingError.unavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw LiveBillingError.tooManyPages }
            data.append(byte)
        }
        return data
    }
}

private final class NoBillingRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
