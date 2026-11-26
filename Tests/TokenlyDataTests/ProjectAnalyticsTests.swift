import Foundation
import Testing
@testable import TokenlyData

struct ProjectAnalyticsTests {
    @Test func directoryIncludesAnAdditionalAgentAfterImportingWorkspaceActivity() async throws {
        try await withProjectDatabase { file, folder in
            let repository = try await SQLiteUsageRepository.open(file: file)
            let workspace = folder.appendingPathComponent("Example App")
            try await ingest([request("initial", project: workspace.path, session: "codex-session", input: 10)], into: repository)
            let before = try await repository.projectDirectory(through: now)
            let initial = try #require(before.first)
            #expect(initial.activity.providers == [.codex])

            let key = ProjectSessionKey(provider: .antigravity, session: "antigravity-session")
            try await ingest([request("follow-up", provider: key.provider, project: nil, session: key.session, input: 20)],
                             into: repository)
            _ = try await repository.recordProjectSessions([
                key: ProviderProjectSession(workspace: workspace.path, lastActivity: now)
            ])
            let directory = try await repository.projectDirectory(through: now)
            let updated = try #require(directory.first)
            #expect(directory.count == 1)
            #expect(updated.id == initial.id)
            #expect(updated.activity.providers == [.codex, .antigravity])
            #expect(updated.activity.totals.knownTokens == 38)
            let report = try await repository.projectReports(starting: nil, through: now, calendar: calendar)
            #expect(report.reports[updated.id]?.providers[.codex]?.totals.knownTokens == 14)
            #expect(report.reports[updated.id]?.providers[.antigravity]?.totals.knownTokens == 24)
        }
    }

    @Test func clearsUsageProjectsAndCheckpointsTogether() async throws {
        try await withProjectDatabase { file, folder in
            let repository = try await SQLiteUsageRepository.open(file: file)
            let source = ImportSource(providerID: .codex, sourceID: "clear-fixture")
            let workspace = folder.appendingPathComponent("Old workspace", isDirectory: true)
            let target = try await repository.createProject(at: folder.appendingPathComponent("Corrected workspace"))
            let record = UsageRecord(providerID: .codex, modelID: nil, projectID: workspace.path, sessionID: "session",
                requestID: "clear-fixture", timestamp: now,
                tokens: TokenCounts(freshInput: 10, cachedInput: nil, cacheCreation: nil, output: 3, reasoning: nil),
                estimatedCost: nil, actualCost: nil, sourceID: source.sourceID, reliability: .verified)
            let batch = UsageImportBatch(source: source, expectedCheckpoint: nil,
                nextCheckpoint: ImportCheckpoint(sourceVersion: "fixture", position: 1), records: [record])
            _ = try await repository.ingest(batch)
            let session = ProjectSessionKey(provider: .codex, session: "session")
            _ = try await repository.recordProjectSessions([session: ProviderProjectSession(workspace: workspace.path, lastActivity: now)])
            try await repository.correctProject(for: session, to: .project(target))
            try await repository.clearHistory()

            let reopened = try await SQLiteUsageRepository.open(file: file)
            #expect(try await reopened.records(matching: UsageQuery()).isEmpty)
            #expect(try await reopened.checkpoint(for: source) == nil)
            let snapshot = try await reopened.projectReports(starting: nil, through: now, calendar: .current)
            #expect(snapshot.catalog.projects.isEmpty && snapshot.catalog.corrections.isEmpty)
            #expect(snapshot.catalog.providerSessions.isEmpty && snapshot.catalog.workspaces.isEmpty)
            #expect(snapshot.reports.isEmpty)
            #expect(try await reopened.ingest(batch).inserted == 1)
        }
    }

    @Test func antigravityReadsNewProjectFromCommittedWALWithoutWaitingForCheckpoint() async throws {
        try await withProjectDatabase { file, folder in
            let provider = folder.appendingPathComponent("antigravity")
            try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: true)
            let index = provider.appendingPathComponent("conversation_summaries.db")
            let writer = try SQLiteDatabase(file: index)
            try writer.execute("PRAGMA journal_mode = WAL")
            try writer.execute("PRAGMA wal_autocheckpoint = 0")
            try writer.execute("CREATE TABLE conversation_summaries (conversation_id TEXT, workspace_uris TEXT, last_modified_time TEXT)")
            let repository = try await SQLiteUsageRepository.open(file: file)
            let importer = AntigravityImporter()
            let project = folder.appendingPathComponent("Live Workspace")
            let insert = try writer.prepare("INSERT INTO conversation_summaries VALUES (?, ?, ?)")
            try insert.bind([.text(UUID().uuidString), .text("[\"\(project.absoluteString)\"]"), .text(now.ISO8601Format())])

            try writer.execute("BEGIN IMMEDIATE")
            _ = try insert.step()
            let beforeCommit = try await importer.run(home: folder, repository: repository)
            #expect(!beforeCommit.projectMetadataChanged)
            try writer.execute("COMMIT")

            let wal = URL(fileURLWithPath: index.path + "-wal")
            let databaseBefore = try Data(contentsOf: index)
            let walBefore = try Data(contentsOf: wal)
            let afterCommit = try await importer.run(home: folder, repository: repository)
            #expect(afterCommit.projectMetadataChanged)
            #expect(afterCommit.inserted == 0)
            let directory = try await repository.projectDirectory(through: now)
            #expect(directory.map(\.name) == ["Live Workspace"])
            #expect(directory.first?.activity.providers == [.antigravity])
            #expect(try Data(contentsOf: index) == databaseBefore)
            #expect(try Data(contentsOf: wal) == walBefore)
        }
    }

    @Test func antigravityHistoryBackfillsProjectsWithoutReimportingTokens() async throws {
        try await withProjectDatabase { file, folder in
            let provider = folder.appendingPathComponent("antigravity")
            try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: true)
            let working = folder.appendingPathComponent("Example App")
            let olderIDEProject = folder.appendingPathComponent("Example Site")
            let session = UUID().uuidString.lowercased()
            let localOnly = UUID().uuidString.lowercased()
            let ambiguous = UUID().uuidString.lowercased()
            do {
                let summaries = try SQLiteDatabase(file: provider.appendingPathComponent("conversation_summaries.db"))
                try summaries.execute("CREATE TABLE conversation_summaries (conversation_id TEXT, workspace_uris TEXT, last_modified_time TEXT)")
                let insert = try summaries.prepare("INSERT INTO conversation_summaries VALUES (?, ?, ?)")
                let rows = [(session.uppercased(), [working.absoluteString], now.addingTimeInterval(-60)),
                            (localOnly, [olderIDEProject.absoluteString], now.addingTimeInterval(-30)),
                            (ambiguous, [working.absoluteString, olderIDEProject.absoluteString], now.addingTimeInterval(-120))]
                for (id, uris, date) in rows {
                    let json = try String(decoding: JSONEncoder().encode(uris), as: UTF8.self)
                    try insert.bind([.text(id), .text(json), .text(date.ISO8601Format())])
                    _ = try insert.step()
                }
            }
            let repository = try await SQLiteUsageRepository.open(file: file)
            try await ingest([request("metered", provider: .antigravity, project: nil, session: session,
                                      timestamp: now.addingTimeInterval(-90), input: 20),
                              request("ambiguous", provider: .antigravity, project: nil, session: ambiguous,
                                      timestamp: now.addingTimeInterval(-120), input: 5)], into: repository)
            let importer = AntigravityImporter()
            let first = try await importer.run(home: folder, repository: repository)
            #expect(first.projectMetadataChanged)
            #expect(first.inserted == 0)
            let unchanged = try await importer.run(home: folder, repository: repository)
            #expect(!unchanged.projectMetadataChanged)

            let directory = try await repository.projectDirectory(through: now)
            #expect(directory.map(\.name) == ["Example Site", "Example App", "Unassigned"])
            #expect(directory.first?.activity.providers == [.antigravity])
            #expect(directory.first?.activity.totals.knownTokens == nil)
            #expect(directory[1].activity.totals.knownInputTokens == 21)
            #expect(directory[1].activity.totals.output.value == 3)
            let detail = try await repository.projectReports(starting: nil, through: now, calendar: calendar)
            #expect(detail.reports[directory[0].id]?.sessions.count == 1)
            #expect(detail.reports[directory[1].id]?.usage.totals.knownTokens == 24)
            #expect(detail.reports[.unassigned]?.usage.totals.knownTokens == 9)

            let key = ProjectSessionKey(provider: .antigravity, session: session)
            try await repository.correctProject(for: key, to: .unassigned)
            let corrected = try await repository.projectDirectory(through: now)
            #expect(corrected.last?.activity.totals.knownTokens == 33)
            let originals = try await repository.records(matching: UsageQuery(providerID: .antigravity))
            #expect(originals.allSatisfy { $0.projectID == nil })
        }
    }

    @Test func migratesSavedUsageAndGroupsVerifiedRepositorySubfolders() async throws {
        try await withProjectDatabase { file, folder in
            let first = folder.appendingPathComponent("work/App")
            let second = folder.appendingPathComponent("other/App")
            let child = first.appendingPathComponent("Sources")
            let worktree = folder.appendingPathComponent("feature/App")
            let worktreeGit = first.appendingPathComponent(".git/worktrees/feature")
            try FileManager.default.createDirectory(at: worktreeGit, withIntermediateDirectories: true)
            try Data("ref: refs/heads/main".utf8).write(to: first.appendingPathComponent(".git/HEAD"))
            try Data("ref: refs/heads/feature".utf8).write(to: worktreeGit.appendingPathComponent("HEAD"))
            try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
            try Data("gitdir: ../../work/App/.git/worktrees/feature\n".utf8).write(to: worktree.appendingPathComponent(".git"))

            let repository = try await SQLiteUsageRepository.open(file: file)
            let rows = [
                request("root", project: first.path, session: "one", input: 10),
                request("subfolder", project: child.path, session: "one", input: 20),
                request("same-folder-name", project: second.path, session: "two", input: 30),
                request("worktree", project: worktree.path, session: "three", input: 40)
            ]
            try await ingest(rows, into: repository)
            // Reproduce a version-one database while retaining its records and checkpoint.
            let legacy = try SQLiteDatabase(file: file)
            try legacy.execute("""
                DROP TABLE provider_project_sessions;
                DROP TABLE project_session_assignments;
                DROP TABLE project_workspaces;
                DROP TABLE tracked_projects;
                PRAGMA user_version = 1;
                """)

            let reopened = try await SQLiteUsageRepository.open(file: file)
            let report = try await reopened.projectReports(starting: nil, through: now, calendar: calendar)
            let roots = Dictionary(uniqueKeysWithValues: report.catalog.projects.map { ($0.root, $0.id) })
            let firstID = try #require(roots[first.path])
            let secondID = try #require(roots[second.path])
            let worktreeID = try #require(roots[worktree.path])
            #expect(report.catalog.projects.count == 3)
            #expect(report.catalog.workspaces[child.path] == firstID)
            #expect(report.reports[.project(firstID)]?.usage.totals.knownTokens == 38)
            #expect(report.reports[.project(secondID)]?.usage.totals.knownTokens == 34)
            #expect(report.reports[.project(worktreeID)]?.usage.totals.knownTokens == 44)
            let checkpoint = try await reopened.checkpoint(for: source(.codex))
            #expect(checkpoint?.position == 1)
            let original = try await reopened.records(matching: UsageQuery())
            #expect(Set(original.compactMap(\.projectID)) == Set(rows.compactMap(\.projectID)))
        }
    }

    @Test func correctionsPersistAcrossProvidersDateFiltersReportsAndWidgetSnapshots() async throws {
        try await withProjectDatabase { file, folder in
            let first = folder.appendingPathComponent("First")
            let second = folder.appendingPathComponent("Second")
            let repository = try await SQLiteUsageRepository.open(file: file)
            let firstID = try await repository.createProject(at: first)
            let secondID = try await repository.createProject(at: second)
            let start = try #require(calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)))
            try await ingest([
                request("older", project: first.path, session: "old", timestamp: start.addingTimeInterval(-1), input: 100),
                request("edge", project: first.path, session: "shared", timestamp: start, input: 3),
                request("recent", project: second.path, session: nil, input: 7),
                request("future", project: second.path, session: nil, timestamp: now.addingTimeInterval(1), input: 900)
            ], into: repository)
            try await ingest([
                request("edge", provider: .claudeCode, project: nil, session: "shared", input: 13),
                request("missing", provider: .claudeCode, project: first.path, session: "missing", input: nil)
            ], into: repository)

            try await repository.renameProject(secondID, to: "  Renamed project  ")
            let key = ProjectSessionKey(provider: .claudeCode, session: "shared")
            try await repository.correctProject(for: key, to: .project(secondID))
            let missing = ProjectSessionKey(provider: .claudeCode, session: "missing")
            try await repository.correctProject(for: missing, to: .unassigned)
            try await repository.mergeProject(firstID, into: secondID)

            let reopened = try await SQLiteUsageRepository.open(file: file)
            let report = try await reopened.projectReports(starting: start, through: now, calendar: calendar)
            let merged = try #require(report.reports[.project(secondID)])
            #expect(merged.usage.totals.knownTokens == 35)
            #expect(merged.usage.totals.reasoning.value == 3)
            #expect(merged.usage.totals.requestCount == 3)
            #expect(merged.providers[.claudeCode]?.totals.knownTokens == 17)
            #expect(merged.providers[.codex]?.totals.knownTokens == 18)
            #expect(merged.models[ProjectModelKey(provider: .codex, model: "fixture-model")]?.totals.knownTokens == 18)
            #expect(merged.sessions.count == 2)
            #expect(merged.sessions[key]?.usage.totals.knownTokens == 17)
            #expect(merged.requestsWithoutSession == 1)
            #expect(report.reports[.unassigned]?.usage.totals.knownTokens == nil)
            #expect(report.reports[.unassigned]?.usage.incompleteRequests == 1)
            #expect(report.catalog.redirects[firstID] == secondID)

            let projects = try #require(report.widgetProjects(calendar: calendar))
            let project = try #require(projects.project(for: firstID))
            #expect(project.id == secondID)
            #expect(project.name == "Renamed project")
            #expect(project.tokens == merged.usage.totals.knownTokens)
            #expect(project.days.count == 7)
            #expect(project.days.first?.tokens == 7)
            #expect(project.days.last?.tokens == 28)
            let snapshot = WidgetSnapshot(version: WidgetSnapshot.currentVersion, isDemo: false, quotas: .unavailable,
                                          usage: nil, projects: projects)
            let exported = folder.appendingPathComponent("fixture-widget.json")
            try WidgetSnapshotStore.write(snapshot, to: exported)
            #expect(WidgetSnapshotStore.load(from: exported) == snapshot)
            let json = try String(contentsOf: exported, encoding: .utf8)
            #expect(!json.contains(folder.path))
            #expect(!json.contains("fixture-model"))
            #expect(!json.contains("shared"))
            #expect(TokenlyWidgetLink(url: TokenlyWidgetLink.project(firstID).url) == .project(firstID))
            #expect(TokenlyWidgetLink(url: URL(string: "tokenly://projects/unknown")!) == nil)

            await #expect(throws: UsageStoreError.invalidProjectChange) {
                try await reopened.mergeProject(secondID, into: firstID)
            }
            try await reopened.restoreProject(firstID)
            try await reopened.correctProject(for: key, to: nil)
            let restored = try await reopened.projectReports(starting: nil, through: now, calendar: calendar)
            #expect(restored.reports[.project(firstID)]?.usage.totals.knownTokens == 111)
            #expect(restored.reports[.project(secondID)]?.usage.totals.knownTokens == 11)
            #expect(restored.reports[.unassigned]?.usage.totals.knownTokens == 17)
            #expect(restored.reports[.unassigned]?.usage.totals.requestCount == 2)
            let originals = try await reopened.records(matching: UsageQuery(providerID: .claudeCode))
            #expect(originals.first { $0.requestID == "edge" }?.projectID == nil)
        }
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func request(_ id: String, provider: ProviderID = .codex, project: String?, session: String?,
                         timestamp: Date? = nil, input: Int64?) -> UsageRecord {
        UsageRecord(providerID: provider, modelID: "fixture-model", projectID: project, sessionID: session,
                    requestID: id, timestamp: timestamp ?? now,
                    tokens: TokenCounts(freshInput: input, cachedInput: input.map { _ in 1 }, cacheCreation: nil,
                                        output: input.map { _ in 3 }, reasoning: input.map { _ in 1 }),
                    estimatedCost: nil, actualCost: nil, sourceID: source(provider).sourceID,
                    reliability: input == nil ? .incomplete : .verified)
    }

    private func source(_ provider: ProviderID) -> ImportSource {
        ImportSource(providerID: provider, sourceID: "fixture")
    }

    private func ingest(_ rows: [UsageRecord], into repository: SQLiteUsageRepository) async throws {
        let first = try #require(rows.first)
        _ = try await repository.ingest(UsageImportBatch(source: source(first.providerID), expectedCheckpoint: nil,
                                                         nextCheckpoint: ImportCheckpoint(sourceVersion: "fixture-v1", position: 1),
                                                         records: rows))
    }

    private func withProjectDatabase(_ body: (URL, URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder.appendingPathComponent("fixture.sqlite"), folder)
    }
}
