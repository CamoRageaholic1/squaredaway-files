import Foundation
import SQLite3

/// Minimal wrapper over the system SQLite3 library. Every value is bound, never spliced into SQL text.
final class SQLiteDatabase {
    enum Value: Equatable {
        case int(Int64), double(Double), text(String), null

        var int: Int64? { if case .int(let v) = self { return v } else { return nil } }
        var double: Double? {
            switch self { case .double(let v): return v; case .int(let v): return Double(v); default: return nil }
        }
        var text: String? { if case .text(let v) = self { return v } else { return nil } }
    }

    struct Failure: Error, LocalizedError {
        let message: String
        var code: Int32 = 0
        var errorDescription: String? { message }
        /// The file is not a usable database (damaged, or something else entirely).
        var isDamaged: Bool { code == SQLITE_CORRUPT || code == SQLITE_NOTADB }
    }

    private var handle: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// `readOnly`: opens an existing file only, and nothing is ever written through this connection.
    init(path: String, readOnly: Bool = false) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW | SQLITE_OPEN_FULLMUTEX
                             : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open"
            sqlite3_close(handle)
            handle = nil
            throw Failure(message: message, code: rc)
        }
        sqlite3_extended_result_codes(handle, 0)
        // Extension loading is compiled out of the system SQLite (no sqlite3_enable_load_extension), so it cannot be turned on.
        sqlite3_busy_timeout(handle, 5_000)
    }

    deinit { sqlite3_close(handle) }

    /// Constant SQL only (schema, pragmas, BEGIN/COMMIT). Values always go through `rows` with bindings.
    func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(handle, sql, nil, nil, &error) // squaredaway:sql-literal-ok
        guard rc == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(error)
            throw Failure(message: message, code: rc)
        }
    }

    func run(_ sql: String, _ args: [Value] = []) throws {
        _ = try rows(sql, args)
    }

    func rows(_ sql: String, _ args: [Value] = []) throws -> [[Value]] {
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard prepared == SQLITE_OK else { throw lastError(prepared) }
        defer { sqlite3_finalize(statement) }
        for (i, arg) in args.enumerated() {
            let index = Int32(i + 1)
            let rc: Int32
            switch arg {
            case .int(let v): rc = sqlite3_bind_int64(statement, index, v)
            case .double(let v): rc = sqlite3_bind_double(statement, index, v)
            case .text(let v): rc = sqlite3_bind_text(statement, index, v, -1, SQLiteDatabase.transient)
            case .null: rc = sqlite3_bind_null(statement, index)
            }
            guard rc == SQLITE_OK else { throw lastError(rc) }
        }
        var result: [[Value]] = []
        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw lastError(rc) }
            var row: [Value] = []
            for column in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: row.append(.int(sqlite3_column_int64(statement, column)))
                case SQLITE_FLOAT: row.append(.double(sqlite3_column_double(statement, column)))
                case SQLITE_TEXT: row.append(.text(String(cString: sqlite3_column_text(statement, column))))
                default: row.append(.null)
                }
            }
            result.append(row)
        }
        return result
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func lastError(_ rc: Int32) -> Failure {
        Failure(message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "no database", code: rc)
    }
}

extension SQLiteDatabase.Value {
    init(_ s: String?) { self = s.map { .text($0) } ?? .null }
    init(_ i: Int64?) { self = i.map { .int($0) } ?? .null }
    init(_ u: UInt64?) { self = u.map { .int(Int64(bitPattern: $0)) } ?? .null }
}
