import Foundation

enum AntigravityProjectHistory {
    // Read only compact workspace metadata. The provider index also contains conversation text.
    static func read(home: URL, folders: [String]) throws -> [ProjectSessionKey: ProviderProjectSession] {
        var sessions: [ProjectSessionKey: ProviderProjectSession] = [:]
        for folder in folders {
            try Task.checkCancellation()
            let directory = home.appendingPathComponent(folder, isDirectory: true)
            guard let kind = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  kind.isDirectory == true, kind.isSymbolicLink != true else { continue }
            let file = directory.appendingPathComponent("conversation_summaries.db")
            guard let before = fingerprint(file), before.size <= 128 * 1024 * 1024 else { continue }
            let wal = URL(fileURLWithPath: file.path + "-wal")
            let sharedMemory = URL(fileURLWithPath: file.path + "-shm")
            let rows: [ProjectSessionKey: ProviderProjectSession]
            if fingerprint(wal) != nil, let memory = fingerprint(sharedMemory), memory.size > 0 {
                // SQLite selects the latest committed snapshot while the provider is running.
                guard let live = try? read(file, access: .readOnly) else { continue }
                rows = live
            } else {
                let journal = URL(fileURLWithPath: file.path + "-journal")
                guard isAbsentOrEmpty(wal), isAbsentOrEmpty(journal),
                      let saved = try? read(file, access: .immutable),
                      fingerprint(file) == before, isAbsentOrEmpty(wal), isAbsentOrEmpty(journal) else { continue }
                rows = saved
            }
            for (key, candidate) in rows {
                if let current = sessions[key] {
                    if candidate.lastActivity < current.lastActivity { continue }
                    if candidate.lastActivity == current.lastActivity && candidate.workspace != current.workspace {
                        sessions[key] = ProviderProjectSession(workspace: nil, lastActivity: current.lastActivity)
                        continue
                    }
                }
                sessions[key] = candidate
            }
        }
        return sessions
    }

    private static func read(_ file: URL, access: SQLiteDatabase.Access) throws -> [ProjectSessionKey: ProviderProjectSession] {
        let source = try SQLiteDatabase(file: file, access: access)
        let rows = try source.prepare("""
            SELECT conversation_id,
                   CASE WHEN length(workspace_uris) <= 65536 THEN workspace_uris END,
                   CAST(strftime('%s', last_modified_time) AS REAL)
                       + CAST('0.' || substr(strftime('%f', last_modified_time), 4) AS REAL)
            FROM conversation_summaries
            """)
        var result: [ProjectSessionKey: ProviderProjectSession] = [:]
        while try rows.step() {
            try Task.checkCancellation()
            guard let id = rows.text(0).flatMap(UUID.init(uuidString:)), let time = rows.real(2),
                  time.isFinite, time > 0 else { continue }
            let key = ProjectSessionKey(provider: .antigravity, session: id.uuidString.lowercased())
            result[key] = ProviderProjectSession(workspace: workspace(in: rows.text(1)),
                                                 lastActivity: Date(timeIntervalSince1970: time))
        }
        return result
    }

    private static func workspace(in serialized: String?) -> String? {
        guard let serialized, let values = try? JSONDecoder().decode([String].self, from: Data(serialized.utf8)),
              let first = values.first, values.allSatisfy({ $0 == first }),
              let uri = URLComponents(string: first), uri.scheme == "file", (uri.host ?? "").isEmpty,
              uri.user == nil, uri.password == nil, uri.port == nil, uri.query == nil, uri.fragment == nil,
              let path = HistoricalJSONLImport.workspace(uri.path), path != "/" else { return nil }
        return path
    }

    private struct Fingerprint: Equatable {
        let size: Int
        let modifiedAt: Date
        let identity: NSObject
    }

    private static func fingerprint(_ file: URL) -> Fingerprint? {
        let freshURL = URL(fileURLWithPath: file.path)
        guard let properties = try? freshURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                                                                   .fileSizeKey, .contentModificationDateKey, .fileResourceIdentifierKey]),
              properties.isRegularFile == true, properties.isSymbolicLink != true, let size = properties.fileSize,
              let date = properties.contentModificationDate, let identity = properties.fileResourceIdentifier as? NSObject else {
            return nil
        }
        return Fingerprint(size: size, modifiedAt: date, identity: identity)
    }

    private static func isAbsentOrEmpty(_ file: URL) -> Bool {
        do {
            let freshURL = URL(fileURLWithPath: file.path)
            let values = try freshURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            return values.isRegularFile == true && values.isSymbolicLink != true && values.fileSize == 0
        } catch let error as CocoaError {
            return error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
        } catch {
            return false
        }
    }
}
