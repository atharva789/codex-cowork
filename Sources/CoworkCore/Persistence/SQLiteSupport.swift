import Foundation
import SQLite3

enum SQLiteStoreError: Error, LocalizedError {
    case openDatabase(path: String, message: String)
    case prepareStatement(message: String)
    case executeStatement(message: String)
    case bindValue(message: String)
    case missingColumn(name: String)
    case decodePayload(message: String)

    var errorDescription: String? {
        switch self {
        case let .openDatabase(path, message):
            return "Failed to open database at \(path): \(message)"
        case let .prepareStatement(message):
            return "Failed to prepare SQLite statement: \(message)"
        case let .executeStatement(message):
            return "Failed to execute SQLite statement: \(message)"
        case let .bindValue(message):
            return "Failed to bind SQLite value: \(message)"
        case let .missingColumn(name):
            return "SQLite column \(name) was missing."
        case let .decodePayload(message):
            return "Failed to decode payload: \(message)"
        }
    }
}

final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(url: URL) throws {
        let path = url.path
        if sqlite3_open(path, &handle) != SQLITE_OK {
            let message = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            throw SQLiteStoreError.openDatabase(path: path, message: message)
        }

        try execute(
            """
            PRAGMA journal_mode = WAL;
            PRAGMA foreign_keys = ON;
            PRAGMA synchronous = NORMAL;
            """
        )
    }

    deinit {
        sqlite3_close(handle)
    }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw SQLiteStoreError.executeStatement(message: lastErrorMessage())
        }
    }

    func withStatement<T>(
        _ sql: String,
        bind: ((OpaquePointer?) throws -> Void)? = nil,
        body: (OpaquePointer?) throws -> T
    ) throws -> T {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteStoreError.prepareStatement(message: lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }

        if let bind {
            try bind(statement)
        }
        return try body(statement)
    }

    func step(_ statement: OpaquePointer?) throws -> Int32 {
        let result = sqlite3_step(statement)
        switch result {
        case SQLITE_ROW, SQLITE_DONE:
            return result
        default:
            throw SQLiteStoreError.executeStatement(message: lastErrorMessage())
        }
    }

    func lastErrorMessage() -> String {
        String(cString: sqlite3_errmsg(handle))
    }
}

@discardableResult
func bindText(_ value: String?, at index: Int32, in statement: OpaquePointer?) throws -> Int32 {
    if let value {
        let result = sqlite3_bind_text(statement, index, value, -1, SQLITE_TRANSIENT)
        guard result == SQLITE_OK else {
            throw SQLiteStoreError.bindValue(message: "text at index \(index)")
        }
        return result
    }
    let result = sqlite3_bind_null(statement, index)
    guard result == SQLITE_OK else {
        throw SQLiteStoreError.bindValue(message: "null at index \(index)")
    }
    return result
}

@discardableResult
func bindDouble(_ value: Double?, at index: Int32, in statement: OpaquePointer?) throws -> Int32 {
    if let value {
        let result = sqlite3_bind_double(statement, index, value)
        guard result == SQLITE_OK else {
            throw SQLiteStoreError.bindValue(message: "double at index \(index)")
        }
        return result
    }
    let result = sqlite3_bind_null(statement, index)
    guard result == SQLITE_OK else {
        throw SQLiteStoreError.bindValue(message: "null at index \(index)")
    }
    return result
}

@discardableResult
func bindInt(_ value: Int32?, at index: Int32, in statement: OpaquePointer?) throws -> Int32 {
    if let value {
        let result = sqlite3_bind_int(statement, index, value)
        guard result == SQLITE_OK else {
            throw SQLiteStoreError.bindValue(message: "int at index \(index)")
        }
        return result
    }
    let result = sqlite3_bind_null(statement, index)
    guard result == SQLITE_OK else {
        throw SQLiteStoreError.bindValue(message: "null at index \(index)")
    }
    return result
}

func textColumn(_ statement: OpaquePointer?, index: Int32) -> String? {
    guard let text = sqlite3_column_text(statement, index) else {
        return nil
    }
    return String(cString: text)
}

func doubleColumn(_ statement: OpaquePointer?, index: Int32) -> Double? {
    guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
        return nil
    }
    return sqlite3_column_double(statement, index)
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
