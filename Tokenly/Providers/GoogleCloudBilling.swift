import Foundation

struct GoogleBillingExport: Identifiable, Sendable {
    let account: LiveBillingClient.GoogleBillingAccount
    let report: LiveBillingReport?
    let status: String

    var id: String { account.id }
}

extension LiveBillingClient {
    private static let bigQuery = "https://bigquery.googleapis.com/bigquery/v2/projects"
    private static let maximumExportRows = 50_000

    private struct ProjectList: Decodable {
        struct Project: Decodable { let projectId: String }
        let projectBillingInfo: [Project]?
        let nextPageToken: String?
    }

    private struct DatasetList: Decodable {
        struct Dataset: Decodable {
            struct Reference: Decodable { let datasetId: String }
            let datasetReference: Reference
        }
        let datasets: [Dataset]?
        let nextPageToken: String?
        let unreachable: [String]?
    }

    private struct TableList: Decodable {
        struct Table: Decodable {
            struct Reference: Decodable { let tableId: String }
            let tableReference: Reference
            let type: String
        }
        let tables: [Table]?
        let nextPageToken: String?
    }

    private struct ExportPage: Decodable {
        struct Row: Decodable {
            struct Cell: Decodable {
                struct Credit: Decodable {
                    struct Record: Decodable { let f: [Amount] }
                    struct Amount: Decodable { let v: String }
                    let v: Record
                }
                let text: String?
                let credits: [Credit]?

                enum CodingKeys: String, CodingKey { case v }

                init(from decoder: any Decoder) throws {
                    let fields = try decoder.container(keyedBy: CodingKeys.self)
                    if let value = try? fields.decode(String.self, forKey: .v) {
                        text = value
                        credits = nil
                    } else {
                        text = nil
                        credits = try fields.decodeIfPresent([Credit].self, forKey: .v)
                    }
                }
            }
            let f: [Cell]
        }
        let rows: [Row]?
        let totalRows: String?
        let pageToken: String?
    }

    func googleExports(accounts: [GoogleBillingAccount], token: String, now: Date = .now) async throws -> [GoogleBillingExport] {
        guard !accounts.isEmpty else { return [] }
        let names = Set(accounts.compactMap { Self.standardTableName($0.name) })
        let headers = ["Authorization": "Bearer " + token]
        var locations: [String: Set<String>] = [:]
        var incomplete = accounts.count > 20
        var projects = Set<String>()
        for account in accounts.prefix(20) where Self.standardTableName(account.name) != nil {
            do {
                projects.formUnion(try await googleProjects(account: account.name, headers: headers))
            } catch {
                try Task.checkCancellation()
                incomplete = true
            }
        }

        var remainingDatasets = 120
        for project in projects.sorted().prefix(40) {
            guard remainingDatasets > 0 else { incomplete = true; break }
            do {
                let (datasets, unreachable) = try await googleDatasets(project: project, headers: headers)
                if unreachable || datasets.count > remainingDatasets { incomplete = true }
                for dataset in datasets.prefix(remainingDatasets) {
                    remainingDatasets -= 1
                    let base = Self.bigQuery + "/\(project)/datasets/\(dataset)/tables"
                    do {
                        try await pages(limit: 4) { cursor in
                            let page: TableList = try await get(base, query: adding(cursor, as: "pageToken", to: [
                                "maxResults": "500", "fields": "tables(tableReference(tableId),type),nextPageToken"
                            ]), headers: headers)
                            for table in page.tables ?? [] where table.type == "TABLE" && names.contains(table.tableReference.tableId) {
                                let name = table.tableReference.tableId
                                locations[name, default: []].insert(project + "." + dataset + "." + name)
                            }
                            return page.nextPageToken
                        }
                    } catch {
                        try Task.checkCancellation()
                        incomplete = true
                    }
                }
            } catch {
                try Task.checkCancellation()
                incomplete = true
            }
        }
        incomplete = incomplete || projects.count > 40

        var results: [GoogleBillingExport] = []
        for account in accounts {
            let name = Self.standardTableName(account.name)
            let candidates = name.flatMap { locations[$0] } ?? []
            let report: LiveBillingReport?
            let status: String
            if candidates.count > 1 {
                report = nil
                status = "Multiple standard exports found. Spending requires a single export."
            } else if let table = candidates.first {
                do {
                    let result = try await googleStandardReport(table, accountName: account.name, headers: headers, now: now)
                    report = result
                    status = result.buckets.isEmpty ? "The export has no complete billing days yet." : "Reported cloud costs"
                } catch {
                    try Task.checkCancellation()
                    report = nil
                    switch error {
                    case LiveBillingError.unauthorized: status = "Export found. This account needs permission to read its rows."
                    case LiveBillingError.tooManyPages: status = "The export exceeds the automatic read limit."
                    case LiveBillingError.invalidReport: status = "The export couldn’t be verified. Try refreshing."
                    default: status = "The export couldn’t be read. Try refreshing."
                    }
                }
            } else {
                report = nil
                status = incomplete ? "Export search was incomplete. Check BigQuery access or try refreshing." :
                    "No standard billing export is visible to this account."
            }
            results.append(GoogleBillingExport(account: account, report: report, status: status))
        }
        return results
    }

    private func googleProjects(account: String, headers: [String: String]) async throws -> Set<String> {
        let endpoint = "https://cloudbilling.googleapis.com/v1/\(account)/projects"
        var projects = Set<String>()
        try await pages(limit: 4) { cursor in
            let page: ProjectList = try await get(endpoint, query: adding(cursor, as: "pageToken", to: [
                "pageSize": "100", "fields": "projectBillingInfo(projectId),nextPageToken"
            ]), headers: headers)
            projects.formUnion((page.projectBillingInfo ?? []).map(\.projectId).filter(Self.validGoogleProject))
            return page.nextPageToken
        }
        return projects
    }

    private func googleDatasets(project: String, headers: [String: String]) async throws -> ([String], Bool) {
        var datasets = Set<String>()
        var unreachable = false
        try await pages(limit: 4) { cursor in
            let page: DatasetList = try await get(Self.bigQuery + "/\(project)/datasets",
                query: adding(cursor, as: "pageToken", to: [
                    "maxResults": "200", "fields": "datasets(datasetReference(datasetId)),nextPageToken,unreachable"
                ]), headers: headers)
            if page.unreachable?.isEmpty == false { unreachable = true }
            for entry in page.datasets ?? [] {
                let dataset = entry.datasetReference.datasetId
                guard Self.validGoogleTablePart(dataset) else { continue }
                datasets.insert(dataset)
            }
            return page.nextPageToken
        }
        return (datasets.sorted(), unreachable)
    }

    private static func standardTableName(_ account: String) -> String? {
        let parts = account.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == "billingAccounts",
              parts[1].range(of: #"^[A-Z0-9]{6}(-[A-Z0-9]{6}){2}$"#, options: .regularExpression) != nil else { return nil }
        return "gcp_billing_export_v1_" + parts[1].replacingOccurrences(of: "-", with: "_")
    }

    private func googleStandardReport(_ configuration: String, accountName: String, headers: [String: String],
                                      now: Date) async throws -> LiveBillingReport {
        let table = try Self.googleTable(configuration)
        let metadata: GoogleSchema = try await get(table, query: [
            "fields": "type,numRows,schema(fields(name,type,mode,fields(name,type,mode)))"
        ], headers: headers)
        guard metadata.type == "TABLE", let rows = metadata.numRows.flatMap(Int.init), rows >= 0 else {
            throw LiveBillingError.invalidReport
        }
        guard rows <= Self.maximumExportRows else { throw LiveBillingError.tooManyPages }

        let required = ["billing_account_id": "STRING", "usage_start_time": "TIMESTAMP",
                        "currency": "STRING", "cost": "FLOAT", "credits": "RECORD"]
        let columns = metadata.schema.fields.filter { required[$0.name] != nil }
        guard columns.count == required.count, Set(columns.map(\.name)).count == required.count,
              columns.allSatisfy({ field in
                  let type = ["FLOAT64": "FLOAT", "STRUCT": "RECORD"][field.type] ?? field.type
                  guard type == required[field.name] else { return false }
                  if field.name == "credits" {
                      return field.mode == "REPEATED" && field.fields?.contains {
                          $0.name == "amount" && ["FLOAT", "FLOAT64"].contains($0.type) && $0.mode != "REPEATED"
                      } == true
                  }
                  return field.mode != "REPEATED"
              }) else { throw LiveBillingError.invalidReport }

        let projected = columns.map { $0.name == "credits" ? "credits.amount" : $0.name }
        let names = columns.map(\.name)
        guard let accountIndex = names.firstIndex(of: "billing_account_id"),
              let usageIndex = names.firstIndex(of: "usage_start_time"),
              let currencyIndex = names.firstIndex(of: "currency"),
              let costIndex = names.firstIndex(of: "cost"),
              let creditIndex = names.firstIndex(of: "credits") else { throw LiveBillingError.invalidReport }
        let cutoff = floor(now.timeIntervalSince1970 / 86_400) * 86_400
        let expectedAccountID = String(accountName.dropFirst("billingAccounts/".count))
        var chargesByDay: [Date: [String: Decimal]] = [:]
        var creditsByDay: [Date: [String: Decimal]] = [:]
        var count = 0
        try await pages(limit: 100) { cursor in
            let page: ExportPage = try await get(table + "/data", query: adding(cursor, as: "pageToken", to: [
                "maxResults": "1000", "selectedFields": projected.joined(separator: ","),
                "formatOptions.useInt64Timestamp": "true", "fields": "totalRows,pageToken,rows"
            ]), headers: headers)
            if let total = page.totalRows, Int(total) != rows { throw LiveBillingError.invalidReport }
            for row in page.rows ?? [] {
                count += 1
                guard count <= rows, row.f.count == names.count,
                      row.f[accountIndex].text == expectedAccountID,
                      let timestamp = row.f[usageIndex].text.flatMap(Int64.init), timestamp >= 0,
                      let currency = row.f[currencyIndex].text?.uppercased(), BillingAmount.currencies.contains(currency),
                      let cost = Self.micros(row.f[costIndex].text) else { throw LiveBillingError.invalidReport }
                let day = Double(timestamp / 86_400_000_000) * 86_400
                guard day < cutoff else { continue }
                var creditTotal = Decimal.zero
                let credits = row.f[creditIndex]
                guard credits.text == nil else { throw LiveBillingError.invalidReport }
                for credit in credits.credits ?? [] {
                    guard credit.v.f.count == 1, let amount = Self.micros(credit.v.f.first?.v) else {
                        throw LiveBillingError.invalidReport
                    }
                    creditTotal += amount
                }
                let date = Date(timeIntervalSince1970: day)
                chargesByDay[date, default: [:]][currency, default: 0] += cost
                creditsByDay[date, default: [:]][currency, default: 0] += creditTotal
            }
            return page.pageToken
        }
        guard count == rows else { throw LiveBillingError.invalidReport }
        let buckets = chargesByDay.keys.sorted().compactMap { start -> ImportedAPICost? in
            guard let charges = chargesByDay[start]?.mapValues({ $0 / 1_000_000 }),
                  let credits = creditsByDay[start]?.mapValues({ $0 / 1_000_000 }) else { return nil }
            return ImportedAPICost(start: start, end: start.addingTimeInterval(86_400),
                                   amounts: charges.merging(credits, uniquingKeysWith: +),
                                   chargesBeforeCredits: charges, credits: credits)
        }
        let coverage = buckets.first.flatMap { first in buckets.last.map { DateInterval(start: first.start, end: $0.end) } }
        return LiveBillingReport(fetchedAt: now, coverage: coverage, buckets: buckets)
    }

    private static func micros(_ input: String?) -> Decimal? {
        guard let input, input.utf8.count <= 60,
              input.range(of: #"^-?[0-9]+(\.[0-9]+)?([Ee][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
              var value = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")),
              !value.isNaN, abs(value) <= 100_000_000_000 else { return nil }
        value *= 1_000_000
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return rounded
    }
}
