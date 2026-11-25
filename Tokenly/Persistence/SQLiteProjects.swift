import Foundation

struct SQLiteProjects {
    let database: SQLiteDatabase

    static let schema = """
        CREATE TABLE tracked_projects (
            id TEXT PRIMARY KEY,
            root TEXT NOT NULL UNIQUE,
            name TEXT NOT NULL,
            merged_into TEXT REFERENCES tracked_projects(id)
        ) STRICT, WITHOUT ROWID;

        CREATE TABLE project_workspaces (
            path TEXT PRIMARY KEY,
            project_id TEXT NOT NULL REFERENCES tracked_projects(id)
        ) STRICT, WITHOUT ROWID;

        CREATE TABLE project_session_assignments (
            provider_id TEXT NOT NULL,
            session_id TEXT NOT NULL,
            project_id TEXT REFERENCES tracked_projects(id),
            PRIMARY KEY (provider_id, session_id)
        ) STRICT, WITHOUT ROWID;
        """

    static let providerSessionsSchema = """
        CREATE TABLE provider_project_sessions (
            provider_id TEXT NOT NULL,
            session_id TEXT NOT NULL,
            workspace TEXT REFERENCES project_workspaces(path),
            last_activity REAL NOT NULL,
            PRIMARY KEY (provider_id, session_id)
        ) STRICT, WITHOUT ROWID;
        """

    func record(_ sessions: [ProjectSessionKey: ProviderProjectSession]) throws -> Bool {
        let upsert = try database.prepare("""
            INSERT INTO provider_project_sessions(provider_id, session_id, workspace, last_activity)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(provider_id, session_id) DO UPDATE SET
                workspace = CASE WHEN excluded.last_activity = last_activity AND excluded.workspace IS NOT workspace
                                 THEN NULL ELSE excluded.workspace END,
                last_activity = excluded.last_activity
            WHERE excluded.last_activity > last_activity
                OR (excluded.last_activity = last_activity AND workspace IS NOT NULL AND excluded.workspace IS NOT workspace)
            """)
        for workspace in Set(sessions.values.compactMap(\.workspace)).sorted() {
            try register(workspace: workspace)
        }
        var changed = false
        for (key, session) in sessions {
            try Task.checkCancellation()
            try upsert.bind([.text(key.provider.rawValue), .text(key.session),
                             session.workspace.map(SQLiteValue.text) ?? .null,
                             .real(session.lastActivity.timeIntervalSinceReferenceDate)])
            _ = try upsert.step()
            changed = changed || database.changes > 0
        }
        return changed
    }

    func registerExistingWorkspaces() throws {
        let rows = try database.prepare("SELECT DISTINCT project_id FROM usage_records WHERE project_id IS NOT NULL")
        while try rows.step() {
            guard let path = rows.text(0) else { throw UsageStoreError.corruptData }
            try register(workspace: path)
        }
    }

    func register(workspace path: String) throws {
        guard let workspace = Self.fileURL(path) else { return }
        let exists = try database.prepare("SELECT 1 FROM project_workspaces WHERE path = ?")
        try exists.bind([.text(path)])
        guard try !exists.step() else { return }

        let project = try project(for: Self.gitRoot(for: workspace))
        let insert = try database.prepare("INSERT INTO project_workspaces(path, project_id) VALUES (?, ?)")
        try insert.bind([.text(path), .text(project.uuidString)])
        _ = try insert.step()
    }

    func project(for root: URL) throws -> UUID {
        let query = try database.prepare("SELECT id FROM tracked_projects WHERE root = ?")
        try query.bind([.text(root.path)])
        if try query.step() { return try Self.uuid(query.text(0)) }

        let id = UUID()
        let insert = try database.prepare("INSERT INTO tracked_projects(id, root, name) VALUES (?, ?, ?)")
        try insert.bind([.text(id.uuidString), .text(root.path), .text(root.lastPathComponent.isEmpty ? root.path : root.lastPathComponent)])
        _ = try insert.step()
        return id
    }

    func catalog() throws -> ProjectCatalog {
        let definitions = try database.prepare("SELECT id, root, name, merged_into FROM tracked_projects ORDER BY name COLLATE NOCASE, root")
        var projects: [TrackedProject] = []
        while try definitions.step() {
            guard let root = definitions.text(1), let name = definitions.text(2) else {
                throw UsageStoreError.corruptData
            }
            projects.append(TrackedProject(id: try Self.uuid(definitions.text(0)), root: root, name: name,
                                           mergedInto: try definitions.text(3).map(Self.uuid)))
        }

        let byID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        func resolve(_ id: UUID) throws -> UUID {
            var current = id
            var visited = Set<UUID>()
            while visited.insert(current).inserted, let project = byID[current] {
                guard let target = project.mergedInto else { return current }
                current = target
            }
            throw UsageStoreError.corruptData
        }

        let workspaceRows = try database.prepare("SELECT path, project_id FROM project_workspaces")
        var workspaces: [String: UUID] = [:]
        while try workspaceRows.step() {
            guard let path = workspaceRows.text(0) else { throw UsageStoreError.corruptData }
            workspaces[path] = try resolve(Self.uuid(workspaceRows.text(1)))
        }
        let sessionRows = try database.prepare("SELECT provider_id, session_id, project_id FROM project_session_assignments")
        var corrections: [ProjectSessionKey: ProjectSelection] = [:]
        while try sessionRows.step() {
            guard let provider = sessionRows.text(0).flatMap(ProviderID.init(rawValue:)),
                  let session = sessionRows.text(1) else { throw UsageStoreError.corruptData }
            let key = ProjectSessionKey(provider: provider, session: session)
            let target = try sessionRows.text(2).map { try resolve(Self.uuid($0)) }
            corrections[key] = target.map(ProjectSelection.project) ?? .unassigned
        }
        var redirects: [UUID: UUID] = [:]
        for project in projects where project.mergedInto != nil { redirects[project.id] = try resolve(project.id) }
        let providerRows = try database.prepare("SELECT provider_id, session_id, workspace, last_activity FROM provider_project_sessions")
        var providerSessions: [ProjectSessionKey: ProviderProjectSession] = [:]
        while try providerRows.step() {
            guard let provider = providerRows.text(0).flatMap(ProviderID.init(rawValue:)),
                  let session = providerRows.text(1), let lastActivity = providerRows.real(3), lastActivity.isFinite else {
                throw UsageStoreError.corruptData
            }
            providerSessions[ProjectSessionKey(provider: provider, session: session)] =
                ProviderProjectSession(workspace: providerRows.text(2), lastActivity: Date(timeIntervalSinceReferenceDate: lastActivity))
        }
        return ProjectCatalog(projects: projects, workspaces: workspaces, corrections: corrections, redirects: redirects,
                              providerSessions: providerSessions)
    }

    func rename(_ id: UUID, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw UsageStoreError.invalidProjectChange
        }
        let update = try database.prepare("UPDATE tracked_projects SET name = ? WHERE id = ? AND merged_into IS NULL")
        try update.bind([.text(name), .text(id.uuidString)])
        _ = try update.step()
        guard database.changes == 1 else { throw UsageStoreError.invalidProjectChange }
    }

    func merge(_ source: UUID, into target: UUID) throws {
        guard source != target else { throw UsageStoreError.invalidProjectChange }
        let update = try database.prepare("""
            UPDATE tracked_projects SET merged_into = ? WHERE id = ? AND merged_into IS NULL
            AND EXISTS (SELECT 1 FROM tracked_projects WHERE id = ? AND merged_into IS NULL)
            """)
        try update.bind([.text(target.uuidString), .text(source.uuidString), .text(target.uuidString)])
        _ = try update.step()
        guard database.changes == 1 else { throw UsageStoreError.invalidProjectChange }
    }

    func restore(_ id: UUID) throws {
        let update = try database.prepare("UPDATE tracked_projects SET merged_into = NULL WHERE id = ? AND merged_into IS NOT NULL")
        try update.bind([.text(id.uuidString)])
        _ = try update.step()
        guard database.changes == 1 else { throw UsageStoreError.invalidProjectChange }
    }

    func assign(_ session: ProjectSessionKey, to selection: ProjectSelection?) throws {
        let match: [SQLiteValue] = [.text(session.provider.rawValue), .text(session.session)]
        let statement: SQLiteStatement
        var values = match
        switch selection {
        case nil:
            statement = try database.prepare("DELETE FROM project_session_assignments WHERE provider_id = ? AND session_id = ?")
        case .unassigned, .project:
            statement = try database.prepare("""
                INSERT INTO project_session_assignments(provider_id, session_id, project_id)
                VALUES (?, ?, ?) ON CONFLICT(provider_id, session_id) DO UPDATE SET project_id = excluded.project_id
                """)
            if case .project(let id) = selection {
                let check = try database.prepare("SELECT 1 FROM tracked_projects WHERE id = ? AND merged_into IS NULL")
                try check.bind([.text(id.uuidString)])
                guard try check.step() else { throw UsageStoreError.invalidProjectChange }
                values.append(.text(id.uuidString))
            } else {
                values.append(.null)
            }
        }
        try statement.bind(values)
        _ = try statement.step()
    }

    static func fileURL(_ path: String) -> URL? {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    private static func gitRoot(for workspace: URL) -> URL {
        let files = FileManager.default
        var directory: ObjCBool = false
        guard files.fileExists(atPath: workspace.path, isDirectory: &directory), directory.boolValue else { return workspace }
        var candidate = workspace
        while candidate.path != "/" {
            let marker = candidate.appendingPathComponent(".git")
            if files.fileExists(atPath: marker.path, isDirectory: &directory) {
                if directory.boolValue,
                   files.fileExists(atPath: marker.appendingPathComponent("HEAD").path) { return candidate }
                if !directory.boolValue,
                   (try? marker.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                   let file = try? FileHandle(forReadingFrom: marker) {
                    defer { try? file.close() }
                    if let data = try? file.read(upToCount: 16_384), data.count < 16_384,
                       let text = String(data: data, encoding: .utf8), text.hasPrefix("gitdir: "),
                       let path = text.dropFirst(8).split(whereSeparator: \.isNewline).first, !path.utf8.contains(0) {
                        let gitDirectory = URL(fileURLWithPath: String(path), isDirectory: true, relativeTo: candidate)
                        if files.fileExists(atPath: gitDirectory.appendingPathComponent("HEAD").path) { return candidate }
                    }
                }
            }
            candidate.deleteLastPathComponent()
        }
        return workspace
    }

    private static func uuid(_ text: String?) throws -> UUID {
        guard let id = text.flatMap(UUID.init(uuidString:)) else { throw UsageStoreError.corruptData }
        return id
    }
}
