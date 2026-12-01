import Foundation

actor SQLiteUsageRepository: UsageRepository, UsageImportRepository {
    private static let schemaVersion: Int32 = 3
    private static let locale = Locale(identifier: "en_US_POSIX")
    private let database: SQLiteDatabase
    private let checkpointQuery: SQLiteStatement

    static func open(file: URL? = nil) async throws -> SQLiteUsageRepository {
        try Task.checkCancellation()
        return try SQLiteUsageRepository(file: file ?? applicationSupportFile())
    }

    private init(file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let database = try SQLiteDatabase(file: file)
        try database.execute("PRAGMA foreign_keys = ON")
        try Self.migrate(database)
        try database.execute("PRAGMA journal_mode = WAL")
        self.database = database
        checkpointQuery = try database.prepare("""
            SELECT source_version, position FROM import_checkpoints WHERE provider_id = ? AND source_id = ?
            """)
    }

    private static func applicationSupportFile() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return support.appendingPathComponent("Tokenly", isDirectory: true).appendingPathComponent("usage.sqlite")
    }

    func clearHistory() throws {
        try database.execute("PRAGMA secure_delete = ON")
        try database.transaction {
            try database.execute("DELETE FROM provider_project_sessions")
            try database.execute("DELETE FROM project_session_assignments")
            try database.execute("DELETE FROM project_workspaces")
            try database.execute("DELETE FROM tracked_projects")
            try database.execute("DELETE FROM import_checkpoints")
            try database.execute("DELETE FROM usage_records")
        }
        // Readers can keep older WAL frames open. The pages are removed when SQLite can checkpoint.
        try? database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    func records(matching query: UsageQuery) throws -> [UsageRecord] {
        var records: [UsageRecord] = []
        try scan(query, ordered: true) { records.append($0) }
        return records
    }

    func recordCount(for provider: ProviderID, through date: Date) throws -> Int {
        try Task.checkCancellation()
        let statement = try database.prepare("""
            SELECT COUNT(*) FROM usage_records WHERE provider_id = ? AND timestamp <= ?
            """)
        try statement.bind([.text(provider.rawValue), .real(date.timeIntervalSinceReferenceDate)])
        guard try statement.step(), let count = statement.integer(0).flatMap(Int.init(exactly:)) else {
            throw UsageStoreError.corruptData
        }
        return count
    }

    func totals(matching query: UsageQuery) throws -> UsageTotals {
        var totals = UsageTotals()
        try scan(query, ordered: false) { try totals.add($0) }
        return totals
    }

    func workspaceAnalytics(provider: ProviderID?, starting start: Date?, through now: Date,
                            hourly: Bool, calendar: Calendar) throws -> WorkspaceAnalytics {
        try database.transaction(writing: false) {
            let catalog = try SQLiteProjects(database: database).catalog()
            let names = Dictionary(uniqueKeysWithValues: catalog.projects.map { ($0.id, $0.name) })
            var snapshot = WorkspaceAnalytics(names: names)
            try scan(UsageQuery(providerID: provider), ordered: false, starting: start, through: now) { record in
                let bucket = calendar.dateInterval(of: hourly ? .hour : .day, for: record.timestamp)?.start
                    ?? calendar.startOfDay(for: record.timestamp)
                let historyBucket = start == nil ? calendar.dateInterval(of: .month, for: bucket)?.start ?? bucket : bucket
                try snapshot.add(record, project: catalog.selection(for: record), bucket: bucket, historyBucket: historyBucket)
            }
            return snapshot
        }
    }

    func projectReports(starting start: Date?, through now: Date, calendar: Calendar, provider: ProviderID? = nil) throws -> ProjectReports {
        try database.transaction(writing: false) {
            let catalog = try SQLiteProjects(database: database).catalog()
            var reports: [ProjectSelection: ProjectReport] = [:]
            try scan(UsageQuery(providerID: provider), ordered: false, starting: start, through: now) { record in
                try reports[catalog.selection(for: record), default: ProjectReport()].add(record, calendar: calendar)
            }
            for (key, session) in catalog.providerSessions {
                guard provider == nil || key.provider == provider, session.lastActivity <= now, start.map({ session.lastActivity >= $0 }) ?? true,
                      let selection = catalog.selection(for: key, session: session) else { continue }
                reports[selection, default: ProjectReport()].noteSession(key, at: session.lastActivity)
            }
            return ProjectReports(catalog: catalog, reports: reports, today: calendar.startOfDay(for: now))
        }
    }

    func usageReport(range: UsageReportRange, provider: ProviderID?, through now: Date = .now,
                     includeInsights: Bool = false) throws -> UsageReport {
        try database.transaction(writing: false) {
            let catalog = includeInsights ? try SQLiteProjects(database: database).catalog() : nil
            var current = UsageReportPeriod(interval: range.selected)
            var previous = UsageReportPeriod(interval: range.previous)
            var projects: [ProjectSelection: ProjectUsage] = [:]
            var sessions: [ProjectSessionKey: ProjectSessionReport] = [:]
            let combined = DateInterval(start: range.previous.start, end: range.selected.end)
            try scan(UsageQuery(interval: combined, providerID: provider), ordered: false, through: now) { record in
                if record.timestamp < range.selected.start {
                    try previous.add(record, calendar: range.calendar)
                } else {
                    try current.add(record, calendar: range.calendar)
                    if let catalog {
                        try projects[catalog.selection(for: record), default: ProjectUsage()].add(record)
                        if let session = record.sessionID {
                            let key = ProjectSessionKey(provider: record.providerID, session: session)
                            try sessions[key, default: ProjectSessionReport(id: key, timestamp: record.timestamp)].add(record)
                        }
                    }
                }
            }
            let insights = catalog.map { UsageReportInsights.build(projects: projects, sessions: sessions, catalog: $0) }
                ?? UsageReportInsights()
            return UsageReport(range: range, provider: provider, observedAt: now, current: current,
                               previous: previous, insights: insights)
        }
    }

    func financeUsage(starting start: Date?, through now: Date, calendar: Calendar,
                      provider: ProviderID?) throws -> FinanceUsage {
        try database.transaction(writing: false) {
            let catalog = try SQLiteProjects(database: database).catalog()
            let monthStart = calendar.date(byAdding: .month, value: -1, to: now) ?? now
            let yearStart = calendar.date(byAdding: .year, value: -1, to: now) ?? monthStart
            let scanStart = start.map { min($0, yearStart) }
            var report = FinanceUsage()
            let names = Dictionary(uniqueKeysWithValues: catalog.projects.map { ($0.id, $0.name) })
            try scan(UsageQuery(), ordered: false, starting: scanStart, through: now) { record in
                let isInRange = record.timestamp >= (start ?? .distantPast)
                    && (provider == nil || provider == record.providerID)
                if isInRange {
                    let project = catalog.selection(for: record)
                    try report.projects[project, default: UsageTotals()].add(record, includeCatalogEstimate: true)
                    try report.selectedRange.add(record, includeCatalogEstimate: true)
                }
                if record.timestamp >= monthStart {
                    try report.monthly[record.providerID, default: UsageTotals()].add(record, includeCatalogEstimate: true)
                }
                if record.timestamp >= yearStart {
                    try report.yearly[record.providerID, default: UsageTotals()].add(record, includeCatalogEstimate: true)
                }
            }
            report.projectNames = names
            return report
        }
    }

    func projectDirectory(through now: Date) throws -> [ProjectDirectoryEntry] {
        try database.transaction(writing: false) {
            let catalog = try SQLiteProjects(database: database).catalog()
            let calendar = Calendar.current
            var activity: [ProjectSelection: ProjectDirectoryActivity] = [:]
            try scan(UsageQuery(), ordered: false, through: now) { record in
                try activity[catalog.selection(for: record), default: ProjectDirectoryActivity()].add(record, calendar: calendar)
            }
            for (key, session) in catalog.providerSessions {
                guard session.lastActivity <= now, let selection = catalog.selection(for: key, session: session) else { continue }
                activity[selection, default: ProjectDirectoryActivity()].note(key.provider, at: session.lastActivity)
            }
            return ProjectDirectoryEntry.sorted(catalog: catalog, activity: activity)
        }
    }

    func recordProjectSessions(_ sessions: [ProjectSessionKey: ProviderProjectSession]) throws -> Bool {
        guard !sessions.isEmpty else { return false }
        return try database.transaction { try SQLiteProjects(database: database).record(sessions) }
    }

    func createProject(at folder: URL) throws -> UUID {
        guard folder.isFileURL, let root = SQLiteProjects.fileURL(folder.path) else {
            throw UsageStoreError.invalidProjectChange
        }
        return try database.transaction { try SQLiteProjects(database: database).project(for: root) }
    }

    func renameProject(_ id: UUID, to name: String) throws {
        try SQLiteProjects(database: database).rename(id, to: name)
    }

    func mergeProject(_ source: UUID, into target: UUID) throws {
        try SQLiteProjects(database: database).merge(source, into: target)
    }

    func restoreProject(_ id: UUID) throws {
        try SQLiteProjects(database: database).restore(id)
    }

    func correctProject(for session: ProjectSessionKey, to selection: ProjectSelection?) throws {
        try database.transaction { try SQLiteProjects(database: database).assign(session, to: selection) }
    }

    func checkpointSources(for provider: ProviderID) throws -> Set<String> {
        let statement = try database.prepare("SELECT source_id FROM import_checkpoints WHERE provider_id = ?")
        try statement.bind([.text(provider.rawValue)])
        var sources = Set<String>()
        while try statement.step() {
            guard let source = statement.text(0) else { throw UsageStoreError.corruptData }
            sources.insert(source)
        }
        return sources
    }

    func checkpoint(for source: ImportSource) throws -> ImportCheckpoint? {
        // Reset the cached cursor before the actor can suspend or SQLite can checkpoint the WAL.
        defer { checkpointQuery.reset() }
        try checkpointQuery.bind([.text(source.providerID.rawValue), .text(source.sourceID)])
        guard try checkpointQuery.step() else { return nil }
        guard let version = checkpointQuery.text(0), let position = checkpointQuery.integer(1) else {
            throw UsageStoreError.corruptData
        }
        return ImportCheckpoint(sourceVersion: version, position: position)
    }

    func ingest(_ batch: UsageImportBatch) throws -> UsageImportResult {
        try Task.checkCancellation()
        let next = batch.nextCheckpoint
        guard Self.isIdentifier(batch.source.sourceID), Self.isIdentifier(next.sourceVersion), next.position >= 0 else {
            throw UsageStoreError.invalidCheckpoint
        }

        return try database.transaction {
            let current = try checkpoint(for: batch.source)
            let replay = current == next
            guard replay || current == batch.expectedCheckpoint else {
                throw UsageStoreError.checkpointConflict(current: current)
            }
            if let current, current.sourceVersion == next.sourceVersion, next.position < current.position {
                throw UsageStoreError.invalidCheckpoint
            }

            let insert = try database.prepare("""
                INSERT INTO usage_records (\(Self.recordColumns))
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(provider_id, request_id) DO NOTHING
                """)
            var inserted = 0
            var newWorkspaces = Set<String>()
            for record in batch.records {
                try Task.checkCancellation()
                try insert.bind(Self.values(for: record, source: batch.source))
                _ = try insert.step()
                inserted += database.changes
                if database.changes > 0, let workspace = record.projectID {
                    newWorkspaces.insert(workspace)
                }
            }

            try Task.checkCancellation()
            if replay {
                guard inserted == 0 else { throw UsageStoreError.checkpointConflict(current: current) }
            } else {
                let projects = SQLiteProjects(database: database)
                for workspace in newWorkspaces.sorted() {
                    try projects.register(workspace: workspace)
                }
                try save(next, for: batch.source)
            }
            return UsageImportResult(inserted: inserted, duplicates: batch.records.count - inserted)
        }
    }

    private func save(_ checkpoint: ImportCheckpoint, for source: ImportSource) throws {
        let statement = try database.prepare("""
            INSERT INTO import_checkpoints (provider_id, source_id, source_version, position) VALUES (?, ?, ?, ?)
            ON CONFLICT(provider_id, source_id) DO UPDATE SET
                source_version = excluded.source_version, position = excluded.position
            """)
        try statement.bind([
            .text(source.providerID.rawValue), .text(source.sourceID),
            .text(checkpoint.sourceVersion), .integer(checkpoint.position)
        ])
        _ = try statement.step()
    }

    private func scan(_ query: UsageQuery, ordered: Bool, starting start: Date? = nil, through end: Date? = nil,
                      forEach: (UsageRecord) throws -> Void) throws {
        try Task.checkCancellation()
        var conditions: [String] = []
        var values: [SQLiteValue] = []
        if let interval = query.interval {
            conditions += ["timestamp >= ?", "timestamp < ?"]
            values += [.real(interval.start.timeIntervalSinceReferenceDate), .real(interval.end.timeIntervalSinceReferenceDate)]
        }
        if let start {
            conditions.append("timestamp >= ?")
            values.append(.real(start.timeIntervalSinceReferenceDate))
        }
        if let end {
            conditions.append("timestamp <= ?")
            values.append(.real(end.timeIntervalSinceReferenceDate))
        }
        if let provider = query.providerID {
            conditions.append("provider_id = ?")
            values.append(.text(provider.rawValue))
        }
        if let project = query.projectID {
            conditions.append("project_id = ?")
            values.append(.text(project))
        }
        if let model = query.modelID {
            conditions.append("model_id = ?")
            values.append(.text(model))
        }

        var sql = "SELECT \(Self.recordColumns) FROM usage_records"
        if !conditions.isEmpty { sql += " WHERE " + conditions.joined(separator: " AND ") }
        if ordered { sql += " ORDER BY timestamp, provider_id, request_id" }
        let statement = try database.prepare(sql)
        try statement.bind(values)
        while try statement.step() {
            try Task.checkCancellation()
            try forEach(Self.readRecord(statement))
        }
    }

    private static let recordColumns = """
        provider_id, request_id, model_id, project_id, session_id, timestamp, source_id, reliability,
        fresh_input, cached_input, cache_creation, output, reasoning,
        estimated_amount, estimated_currency, actual_amount, actual_currency
        """

    private static func values(for record: UsageRecord, source: ImportSource) throws -> [SQLiteValue] {
        let counts = record.tokens
        let tokenValues = [counts.freshInput, counts.cachedInput, counts.cacheCreation, counts.output, counts.reasoning]
        let timestamp = record.timestamp.timeIntervalSinceReferenceDate

        guard record.providerID == source.providerID, record.sourceID.utf8.elementsEqual(source.sourceID.utf8),
              isIdentifier(record.requestID), timestamp.isFinite,
              tokenValues.compactMap({ $0 }).allSatisfy({ $0 >= 0 }) else { throw UsageStoreError.invalidRecord }
        if let reasoning = counts.reasoning, let output = counts.output, reasoning > output {
            throw UsageStoreError.invalidRecord
        }

        let metadata: [SQLiteValue] = [
            .text(record.providerID.rawValue), .text(record.requestID), record.modelID.map(SQLiteValue.text) ?? .null,
            record.projectID.map(SQLiteValue.text) ?? .null, record.sessionID.map(SQLiteValue.text) ?? .null,
            .real(timestamp), .text(record.sourceID), .text(record.reliability.rawValue)
        ]
        let tokens = tokenValues.map { $0.map(SQLiteValue.integer) ?? .null }
        return try metadata + tokens + costValues(record.estimatedCost) + costValues(record.actualCost)
    }

    private static func costValues(_ cost: UsageCost?) throws -> [SQLiteValue] {
        guard let cost else { return [.null, .null] }
        let currency = cost.currencyCode.utf8
        guard !cost.amount.isNaN, currency.count == 3, currency.allSatisfy({ (65...90).contains($0) }) else {
            throw UsageStoreError.invalidRecord
        }
        var amount = cost.amount
        return [.text(NSDecimalString(&amount, locale)), .text(cost.currencyCode)]
    }

    private static func readRecord(_ row: SQLiteStatement) throws -> UsageRecord {
        guard let provider = row.text(0).flatMap(ProviderID.init(rawValue:)), let request = row.text(1),
              let timestamp = row.real(5), timestamp.isFinite, let source = row.text(6),
              let reliability = row.text(7).flatMap(UsageReliability.init(rawValue:)) else {
            throw UsageStoreError.corruptData
        }
        return UsageRecord(
            providerID: provider, modelID: row.text(2), projectID: row.text(3), sessionID: row.text(4),
            requestID: request, timestamp: Date(timeIntervalSinceReferenceDate: timestamp),
            tokens: TokenCounts(freshInput: row.integer(8), cachedInput: row.integer(9), cacheCreation: row.integer(10),
                                output: row.integer(11), reasoning: row.integer(12)),
            estimatedCost: try readCost(row, amountColumn: 13), actualCost: try readCost(row, amountColumn: 15),
            sourceID: source, reliability: reliability
        )
    }

    private static func readCost(_ row: SQLiteStatement, amountColumn: Int32) throws -> UsageCost? {
        let amount = row.text(amountColumn)
        let currency = row.text(amountColumn + 1)
        if amount == nil && currency == nil { return nil }
        guard let amount, var value = Decimal(string: amount, locale: locale), !value.isNaN,
              let currency, NSDecimalString(&value, locale) == amount else {
            throw UsageStoreError.corruptData
        }
        return UsageCost(amount: value, currencyCode: currency)
    }

    private static func isIdentifier(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !value.utf8.contains(0)
    }

    private static func migrate(_ database: SQLiteDatabase) throws {
        try database.transaction {
            let statement = try database.prepare("PRAGMA user_version")
            guard try statement.step(), let version = statement.integer(0).flatMap(Int32.init(exactly:)) else {
                throw UsageStoreError.corruptData
            }
            switch version {
            case 0:
                try database.execute(initialSchema)
                try database.execute(SQLiteProjects.schema)
                try database.execute(SQLiteProjects.providerSessionsSchema)
                try database.execute("PRAGMA user_version = \(schemaVersion)")
            case 1:
                try database.execute(SQLiteProjects.schema)
                try SQLiteProjects(database: database).registerExistingWorkspaces()
                try database.execute(SQLiteProjects.providerSessionsSchema)
                try database.execute("PRAGMA user_version = \(schemaVersion)")
            case 2:
                try database.execute(SQLiteProjects.providerSessionsSchema)
                try database.execute("PRAGMA user_version = \(schemaVersion)")
            case schemaVersion:
                break
            default:
                throw UsageStoreError.unsupportedSchema(version)
            }
        }
    }

    private static let initialSchema = """
        CREATE TABLE usage_records (
            provider_id TEXT NOT NULL,
            request_id TEXT NOT NULL,
            model_id TEXT,
            project_id TEXT,
            session_id TEXT,
            timestamp REAL NOT NULL,
            source_id TEXT NOT NULL,
            reliability TEXT NOT NULL,
            fresh_input INTEGER CHECK (fresh_input >= 0),
            cached_input INTEGER CHECK (cached_input >= 0),
            cache_creation INTEGER CHECK (cache_creation >= 0),
            output INTEGER CHECK (output >= 0),
            reasoning INTEGER CHECK (reasoning >= 0 AND reasoning <= output),
            estimated_amount TEXT,
            estimated_currency TEXT,
            actual_amount TEXT,
            actual_currency TEXT,
            PRIMARY KEY (provider_id, request_id),
            CHECK ((estimated_amount IS NULL) = (estimated_currency IS NULL)),
            CHECK ((actual_amount IS NULL) = (actual_currency IS NULL))
        ) STRICT, WITHOUT ROWID;

        CREATE INDEX usage_by_time ON usage_records(timestamp);
        CREATE INDEX usage_by_project_time ON usage_records(project_id, timestamp);
        CREATE INDEX usage_by_provider_time ON usage_records(provider_id, timestamp);

        CREATE TABLE import_checkpoints (
            provider_id TEXT NOT NULL,
            source_id TEXT NOT NULL,
            source_version TEXT NOT NULL,
            position INTEGER NOT NULL CHECK (position >= 0),
            PRIMARY KEY (provider_id, source_id)
        ) STRICT, WITHOUT ROWID;
        """
}
