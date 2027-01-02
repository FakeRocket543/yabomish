import Foundation
import SQLite3

/// SQLite persistence for freq/bigram counts, pinned order, and reverse-lookup history.
/// Owns the connection, schema, prepared write statements, and maintenance SQL.
/// All methods except `init` must run on `FreqTracker`'s background queue
/// (or during init before the tracker is shared).
final class FreqStore {
    struct CacheSnapshot {
        let freq: [String: [String: Int]]
        let bigram: [String: [String: Int]]
        let pinned: [String: [String]]
    }

    private var db: OpaquePointer?
    private let path: String
    /// Cap for lookup_history rows（查字是低頻事件，1000 筆≈多年用量）
    private static let lookupCap = 1000

    private var stmtUpsertFreq: OpaquePointer?
    private var stmtUpsertBigram: OpaquePointer?
    private var stmtUpsertPinned: OpaquePointer?
    private var stmtDeletePinned: OpaquePointer?

    init(path: String) {
        self.path = path
        openDB()
    }

    deinit {
        sqlite3_finalize(stmtUpsertFreq)
        sqlite3_finalize(stmtUpsertBigram)
        sqlite3_finalize(stmtUpsertPinned)
        sqlite3_finalize(stmtDeletePinned)
        sqlite3_close(db)
    }

    // MARK: - DB Setup

    private func openDB() {
        guard sqlite3_open(path, &db) == SQLITE_OK else {
            DebugLog.log("FreqTracker sqlite3_open failed: \(path)")
            return
        }
        // Prefs 端也會寫 freq.db：鎖住時等 3 秒再回 SQLITE_BUSY，避免靜默丟學習資料
        sqlite3_busy_timeout(db, 3000)
        exec("PRAGMA journal_mode=WAL")
        exec("PRAGMA synchronous=NORMAL")
        exec("CREATE TABLE IF NOT EXISTS freq(code TEXT, char TEXT, n INTEGER, PRIMARY KEY(code,char))")
        exec("CREATE TABLE IF NOT EXISTS bigram(prev TEXT, char TEXT, n INTEGER, PRIMARY KEY(prev,char))")
        exec("CREATE TABLE IF NOT EXISTS pinned(code TEXT PRIMARY KEY, chars TEXT NOT NULL)")
        exec("CREATE TABLE IF NOT EXISTS lookup_history(id INTEGER PRIMARY KEY AUTOINCREMENT, ts REAL NOT NULL, mode TEXT NOT NULL, query TEXT NOT NULL, char TEXT NOT NULL, code TEXT NOT NULL)")
        // （查字歷史：反查選字記錄，,,LH 檢視、,,RH 清除；不參與候選排序）
        prepare("INSERT INTO freq(code,char,n) VALUES(?1,?2,1) ON CONFLICT(code,char) DO UPDATE SET n=n+1", &stmtUpsertFreq)
        prepare("INSERT INTO bigram(prev,char,n) VALUES(?1,?2,1) ON CONFLICT(prev,char) DO UPDATE SET n=n+1", &stmtUpsertBigram)
        prepare("INSERT OR REPLACE INTO pinned(code,chars) VALUES(?1,?2)", &stmtUpsertPinned)
        prepare("DELETE FROM pinned WHERE code=?1", &stmtDeletePinned)
        secureDBPermissions()
    }

    /// SQLite may create WAL/SHM next to the DB after open; keep sensitive learning data 0600.
    private func secureDBPermissions() {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] {
            let p = path + suffix
            if fm.fileExists(atPath: p) {
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p)
            }
        }
    }

    /// Load freq/bigram/pinned into memory cache snapshots.
    func loadCacheSnapshot() -> CacheSnapshot {
        var freq: [String: [String: Int]] = [:]
        var bigram: [String: [String: Int]] = [:]
        var pinned: [String: [String]] = [:]
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code, char, n FROM freq", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let code = String(cString: sqlite3_column_text(stmt, 0))
                freq[code, default: [:]][String(cString: sqlite3_column_text(stmt, 1))] = Int(sqlite3_column_int(stmt, 2))
            }
        }
        sqlite3_finalize(stmt); stmt = nil
        if sqlite3_prepare_v2(db, "SELECT prev, char, n FROM bigram", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let prev = String(cString: sqlite3_column_text(stmt, 0))
                bigram[prev, default: [:]][String(cString: sqlite3_column_text(stmt, 1))] = Int(sqlite3_column_int(stmt, 2))
            }
        }
        sqlite3_finalize(stmt); stmt = nil
        if sqlite3_prepare_v2(db, "SELECT code, chars FROM pinned", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let code = String(cString: sqlite3_column_text(stmt, 0))
                let chars = String(cString: sqlite3_column_text(stmt, 1))
                pinned[code] = Self.decodePinnedKeys(chars)
            }
        }
        sqlite3_finalize(stmt)
        return CacheSnapshot(freq: freq, bigram: bigram, pinned: pinned)
    }

    // MARK: - Batched learning writes

    /// Must run on bgQueue. Wraps the batch in one SQLite transaction.
    func persistFreq(_ entries: [(String, String)]) {
        guard !entries.isEmpty else { return }
        exec("BEGIN")
        for (code, char) in entries { bindAndStep(stmtUpsertFreq, code, char) }
        exec("COMMIT")
    }

    /// Must run on bgQueue. Wraps the batch in one SQLite transaction.
    func persistBigram(_ entries: [(String, String)]) {
        guard !entries.isEmpty else { return }
        exec("BEGIN")
        for (prev, char) in entries { bindAndStep(stmtUpsertBigram, prev, char) }
        exec("COMMIT")
    }

    /// Must run on bgQueue.
    func resetLearning() {
        exec("DELETE FROM freq")
        exec("DELETE FROM bigram")
    }

    /// Must run on bgQueue.
    func decay(factor: Double) {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE freq SET n=MAX(1,CAST(n*?1 AS INTEGER))", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_double(stmt, 1, factor)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        exec("DELETE FROM freq WHERE n<1")
        // Prune entries that have decayed to minimum (n=1) to prevent unbounded growth
        exec("DELETE FROM freq WHERE n<=1 AND rowid NOT IN (SELECT rowid FROM freq ORDER BY n DESC LIMIT 5000)")
        if sqlite3_prepare_v2(db, "UPDATE bigram SET n=MAX(1,CAST(n*?1 AS INTEGER))", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_double(stmt, 1, factor)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        exec("DELETE FROM bigram WHERE n<1")
        exec("DELETE FROM bigram WHERE n<=1 AND rowid NOT IN (SELECT rowid FROM bigram ORDER BY n DESC LIMIT 5000)")
    }

    // MARK: - Pinned order

    /// Versioned JSON encoding for typed pin keys (`char:字`, `word:詞`) while
    /// keeping legacy bare-character rows readable (`decodePinnedKeys`).
    static func encodePinnedKeys(_ keys: [String]) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: keys, options: []),
           let json = String(data: data, encoding: .utf8) {
            return "k1:" + json
        }
        return keys.joined()
    }

    static func decodePinnedKeys(_ raw: String) -> [String] {
        if raw.hasPrefix("k1:"),
           let data = raw.dropFirst(3).data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String] {
            return arr
        }
        return Array(raw).map(String.init)
    }

    /// Returns false if the pinned upsert statement is unavailable (DB open failure).
    func setPinned(code: String, chars: [String]) -> Bool {
        guard let stmt = stmtUpsertPinned else { return false }
        let encoded = Self.encodePinnedKeys(chars)
        sqlite3_reset(stmt)
        sqlite3_bind_text(stmt, 1, code, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, encoded, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
        return true
    }

    /// Returns false if the pinned delete statement is unavailable (DB open failure).
    func removePinned(code: String) -> Bool {
        guard let stmt = stmtDeletePinned else { return false }
        sqlite3_reset(stmt)
        sqlite3_bind_text(stmt, 1, code, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
        return true
    }

    // MARK: - Lookup history（查字歷史）

    /// Must run on bgQueue.
    func insertLookup(_ e: LookupEntry) {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "INSERT INTO lookup_history(ts,mode,query,char,code) VALUES(?1,?2,?3,?4,?5)", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_double(stmt, 1, e.ts)
            sqlite3_bind_text(stmt, 2, e.mode, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, e.query, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, e.char, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, e.code, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
        exec("DELETE FROM lookup_history WHERE id <= (SELECT MAX(id) FROM lookup_history) - \(Self.lookupCap)")
    }

    /// Most recent lookups, newest first.
    func recentLookups(limit: Int) -> [LookupEntry] {
        var out: [LookupEntry] = []
        var stmt: OpaquePointer?
        let sql = "SELECT mode, query, char, code, ts FROM lookup_history ORDER BY id DESC LIMIT \(max(0, limit))"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(lookupEntry(from: stmt!))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    /// All lookups, oldest-first (for JSON merge/export).
    func allLookups() -> [LookupEntry] {
        var out: [LookupEntry] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT mode, query, char, code, ts FROM lookup_history ORDER BY id", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(lookupEntry(from: stmt!))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func clearLookups() {
        exec("DELETE FROM lookup_history")
    }

    private func lookupEntry(from stmt: OpaquePointer) -> LookupEntry {
        LookupEntry(
            mode: String(cString: sqlite3_column_text(stmt, 0)),
            query: String(cString: sqlite3_column_text(stmt, 1)),
            char: String(cString: sqlite3_column_text(stmt, 2)),
            code: String(cString: sqlite3_column_text(stmt, 3)),
            ts: sqlite3_column_double(stmt, 4))
    }

    // MARK: - Merge / export helpers

    func withTransaction(_ body: () -> Void) {
        exec("BEGIN")
        body()
        exec("COMMIT")
    }

    func upsertMaxFreq(code: String, char: String, n: Int) {
        upsertMax("freq", code, char, n)
    }

    func upsertMaxBigram(prev: String, char: String, n: Int) {
        upsertMax("bigram", prev, char, n)
    }

    private func upsertMax(_ table: String, _ key: String, _ char: String, _ n: Int) {
        let col1 = table == "bigram" ? "prev" : "code"
        let sql = "INSERT INTO \(table)(\(col1),char,n) VALUES(?1,?2,?3) ON CONFLICT(\(col1),char) DO UPDATE SET n=MAX(n,?3)"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, char, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 3, Int32(n))
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func exportCounts() -> (freq: [String: [String: Int]], bigram: [String: [String: Int]]) {
        var freq: [String: [String: Int]] = [:]
        var bigram: [String: [String: Int]] = [:]
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code, char, n FROM freq", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let code = String(cString: sqlite3_column_text(stmt, 0))
                let char = String(cString: sqlite3_column_text(stmt, 1))
                let n = Int(sqlite3_column_int(stmt, 2))
                freq[code, default: [:]][char] = n
            }
        }
        sqlite3_finalize(stmt)
        stmt = nil
        if sqlite3_prepare_v2(db, "SELECT prev, char, n FROM bigram", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let prev = String(cString: sqlite3_column_text(stmt, 0))
                let char = String(cString: sqlite3_column_text(stmt, 1))
                let n = Int(sqlite3_column_int(stmt, 2))
                bigram[prev, default: [:]][char] = n
            }
        }
        sqlite3_finalize(stmt)
        return (freq, bigram)
    }

    // MARK: - SQLite Helpers

    private func exec(_ sql: String) { sqlite3_exec(db, sql, nil, nil, nil) }
    private func prepare(_ sql: String, _ stmt: inout OpaquePointer?) { sqlite3_prepare_v2(db, sql, -1, &stmt, nil) }

    private func bindAndStep(_ stmt: OpaquePointer?, _ key: String, _ char: String) {
        guard let stmt else { return }
        sqlite3_reset(stmt)
        sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, char, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
