import Foundation
import SQLite3

struct ConductorSession {
    var title: String?
    var status: String?
    var model: String?
    var agentType: String?
    var costUsd: Double?
    var contextPct: Double?
    var workspaceName: String?
    var directoryName: String?
    var branch: String?
    var workspacePath: String?
    /// Opens the chat in Conductor.
    var link: String?
    var updatedAt: Double?
}

/// Read-only view of Conductor's sessions, refreshed at most every few seconds.
final class ConductorStore {
    private let path: String
    private var cache: [String: ConductorSession] = [:]
    private var loadedAt = Date.distantPast
    private static let dates: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let refreshInterval: TimeInterval = 3

    init(path: String = NSHomeDirectory() + "/Library/Application Support/com.conductor.app/conductor.db") {
        self.path = path
    }

    func session(id: String) -> ConductorSession? {
        if Date().timeIntervalSince(loadedAt) > Self.refreshInterval { reload() }
        return cache[id]
    }

    private func reload() {
        loadedAt = Date()
        guard FileManager.default.fileExists(atPath: path) else { return }
        var db: OpaquePointer?
        guard sqlite3_open_v2("file:\(path)?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            FileHandle.standardError.write(Data("conductor db: \(String(cString: sqlite3_errmsg(db)))\n".utf8))
            sqlite3_close(db)
            return
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        let query = """
        select s.id, s.title, s.status, s.model, s.agent_type, s.estimated_cost_usd, s.context_used_percent,
               w.workspace_name, w.directory_name, w.branch, w.workspace_path, s.workspace_id, s.updated_at
        from sessions s left join workspaces w on w.id = s.workspace_id
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else {
            FileHandle.standardError.write(Data("conductor db query: \(String(cString: sqlite3_errmsg(db)))\n".utf8))
            return
        }
        defer { sqlite3_finalize(statement) }
        var fresh: [String: ConductorSession] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = text(statement, 0) else { continue }
            fresh[id] = ConductorSession(
                title: text(statement, 1), status: text(statement, 2), model: text(statement, 3),
                agentType: text(statement, 4), costUsd: double(statement, 5), contextPct: double(statement, 6),
                workspaceName: text(statement, 7), directoryName: text(statement, 8), branch: text(statement, 9),
                workspacePath: text(statement, 10),
                link: text(statement, 11).map { "conductor://workspace?id=\($0)&session=\(id)" },
                updatedAt: text(statement, 12).flatMap(Self.dates.date)?.timeIntervalSince1970
            )
        }
        cache = fresh
    }

    private func text(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: value)
    }

    private func double(_ statement: OpaquePointer?, _ column: Int32) -> Double? {
        sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : sqlite3_column_double(statement, column)
    }
}
