import Foundation
import SQLite3

enum SQLiteValue {
    case null
    case text(String)
    case integer(Int64)
    case real(Double)
}

final class SQLiteDatabase {
    enum Access {
        case readWrite
        case readOnly
        case immutable
    }

    private let handle: OpaquePointer

    init(file: URL, access: Access = .readWrite) throws {
        var connection: OpaquePointer?
        let flags: Int32
        let path: String
        switch access {
        case .readWrite:
            flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE
            path = file.path
        case .readOnly:
            flags = SQLITE_OPEN_READONLY
            path = file.path
        case .immutable:
            flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
            path = file.absoluteString + "?immutable=1"
        }
        let code = sqlite3_open_v2(path, &connection, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard code == SQLITE_OK, let connection else {
            let error = Self.error(connection, code: code)
            sqlite3_close(connection)
            throw error
        }
        handle = connection
        try check(sqlite3_busy_timeout(connection, access == .readWrite ? 5_000 : 250))
    }

    deinit { sqlite3_close_v2(handle) }

    var changes: Int { Int(sqlite3_changes(handle)) }

    func execute(_ sql: String) throws {
        try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        var statement: OpaquePointer?
        try check(sqlite3_prepare_v2(handle, sql, -1, &statement, nil))
        guard let statement else { throw UsageStoreError.corruptData }
        return SQLiteStatement(handle: statement, database: self)
    }

    func transaction<T>(writing: Bool = true, _ perform: () throws -> T) throws -> T {
        try execute(writing ? "BEGIN IMMEDIATE" : "BEGIN")
        do {
            let result = try perform()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    fileprivate func check(_ code: Int32) throws {
        guard code == SQLITE_OK else { throw Self.error(handle, code: code) }
    }

    private static func error(_ connection: OpaquePointer?, code: Int32) -> UsageStoreError {
        let message = connection.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) }
            ?? "Could not open the usage database."
        return .sqlite(code: code, message: message)
    }
}

final class SQLiteStatement {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let handle: OpaquePointer
    private let database: SQLiteDatabase

    fileprivate init(handle: OpaquePointer, database: SQLiteDatabase) {
        self.handle = handle
        self.database = database
    }

    deinit { sqlite3_finalize(handle) }

    func reset() {
        sqlite3_reset(handle)
        sqlite3_clear_bindings(handle)
    }

    func bind(_ values: [SQLiteValue]) throws {
        try database.check(sqlite3_reset(handle))
        try database.check(sqlite3_clear_bindings(handle))
        guard values.count == Int(sqlite3_bind_parameter_count(handle)) else { throw UsageStoreError.corruptData }

        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let code: Int32
            switch value {
            case .null: code = sqlite3_bind_null(handle, index)
            case .integer(let value): code = sqlite3_bind_int64(handle, index, value)
            case .real(let value): code = sqlite3_bind_double(handle, index, value)
            case .text(let value):
                code = value.withCString { pointer in
                    sqlite3_bind_text64(handle, index, pointer, UInt64(value.utf8.count), Self.transient, UInt8(SQLITE_UTF8))
                }
            }
            try database.check(code)
        }
    }

    func step() throws -> Bool {
        let code = sqlite3_step(handle)
        switch code {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default:
            try database.check(code)
            return false
        }
    }

    func integer(_ index: Int32) -> Int64? {
        sqlite3_column_type(handle, index) == SQLITE_INTEGER ? sqlite3_column_int64(handle, index) : nil
    }

    func real(_ index: Int32) -> Double? {
        let type = sqlite3_column_type(handle, index)
        guard type == SQLITE_FLOAT || type == SQLITE_INTEGER else { return nil }
        return sqlite3_column_double(handle, index)
    }

    func text(_ index: Int32) -> String? {
        guard sqlite3_column_type(handle, index) == SQLITE_TEXT,
              let bytes = sqlite3_column_text(handle, index) else { return nil }
        let buffer = UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(handle, index)))
        return String(bytes: buffer, encoding: .utf8)
    }
}
