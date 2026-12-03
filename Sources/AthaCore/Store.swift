import Foundation
import SQLite3

public struct StoredDecision: Identifiable, Sendable, Equatable {
    public var id: Int64
    public var notification: NotificationItem
    public var status: NotificationStatus
    public var decision: Decision
    public var decidedAt: Date
    public var context: ContextSnapshot?
    /// +1 (right) / -1 (wrong), or nil when the user has not reviewed this decision.
    public var feedback: Int?
    /// Mode in force when the decision was made (shadow decisions never dismiss).
    public var mode: OperatingMode
    /// nil when no dismissal was attempted.
    public var dismissed: Bool?
    /// Banner detection to final action, in ms.
    public var totalMs: Int?
}

/// Review-window filters.
public enum DecisionFilter: String, CaseIterable, Sendable {
    case all, unreviewed, holds, shows, wrong
    public var label: String {
        switch self {
        case .all: return "All"; case .unreviewed: return "Not reviewed"; case .holds: return "Holds"
        case .shows: return "Shows"; case .wrong: return "Marked wrong"
        }
    }
    var sql: String {
        switch self {
        case .all: return "1=1"
        case .unreviewed: return "f.rating IS NULL"
        case .holds: return "d.action = 'hold'"
        case .shows: return "d.action = 'show'"
        case .wrong: return "f.rating = -1"
        }
    }
}

public enum StoreError: Error, CustomStringConvertible {
    case sqlite(String)
    public var description: String { if case .sqlite(let m) = self { return "sqlite: \(m)" }; return "sqlite" }
}

/// SQLite storage for notifications, decisions, and feedback. One connection on a serial queue.
public final class Store: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.atha.mac.store")
    private static let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Pass ":memory:" in tests.
    public init(path: String) throws {
        if path != ":memory:" {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                    withIntermediateDirectories: true)
        }
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw StoreError.sqlite("open \(path)") }
        try exec("""
        PRAGMA journal_mode=WAL;
        PRAGMA foreign_keys=ON;
        CREATE TABLE IF NOT EXISTS notifications (
            id TEXT PRIMARY KEY,
            banner_id TEXT NOT NULL,
            received_at REAL NOT NULL,
            source_app TEXT NOT NULL,
            app TEXT NOT NULL,
            title TEXT NOT NULL,
            subtitle TEXT NOT NULL,
            body TEXT NOT NULL,
            time_sensitive INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL,
            released_at REAL
        );
        CREATE INDEX IF NOT EXISTS idx_notifications_status ON notifications(status, received_at);
        CREATE TABLE IF NOT EXISTS decisions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            notification_id TEXT NOT NULL REFERENCES notifications(id) ON DELETE CASCADE,
            decided_at REAL NOT NULL,
            action TEXT NOT NULL,
            importance INTEGER,
            reason TEXT NOT NULL,
            source TEXT NOT NULL,
            provider TEXT,
            model TEXT,
            latency_ms INTEGER NOT NULL,
            context_json TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_decisions_notification ON decisions(notification_id);
        CREATE TABLE IF NOT EXISTS feedback (
            decision_id INTEGER PRIMARY KEY REFERENCES decisions(id) ON DELETE CASCADE,
            rating INTEGER NOT NULL CHECK (rating IN (-1, 1)),
            created_at REAL NOT NULL
        );
        """)
        try migrate()
    }

    /// Ordered schema migrations, tracked with PRAGMA user_version. Append only; never edit a shipped one.
    static let migrations: [String] = [
        // 1: window titles used to be stored in the context; they can be page titles, so remove them.
        "UPDATE decisions SET context_json = json_remove(context_json, '$.windowTitle') WHERE context_json IS NOT NULL;",
        // 2: shadow mode. Decisions before this were all made in active mode.
        """
        ALTER TABLE decisions ADD COLUMN mode TEXT NOT NULL DEFAULT 'active';
        ALTER TABLE decisions ADD COLUMN dismissed INTEGER;
        ALTER TABLE decisions ADD COLUMN total_ms INTEGER;
        """,
        // 3: focus engine. Per-decision state, score and threshold; domain label cache (domain + label only).
        """
        ALTER TABLE decisions ADD COLUMN focus_state TEXT;
        ALTER TABLE decisions ADD COLUMN focus_score REAL;
        ALTER TABLE decisions ADD COLUMN threshold INTEGER;
        ALTER TABLE decisions ADD COLUMN related INTEGER;
        ALTER TABLE decisions ADD COLUMN threshold_band TEXT;
        CREATE TABLE domain_labels (
            domain TEXT PRIMARY KEY,
            label TEXT NOT NULL,
            labeled_at REAL NOT NULL
        );
        """,
        // 4: digest deliveries (also records checks that found nothing new, so a slot fires once).
        """
        CREATE TABLE digest_deliveries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            delivered_at REAL NOT NULL,
            kind TEXT NOT NULL,
            item_count INTEGER NOT NULL
        );
        ALTER TABLE notifications ADD COLUMN from_iphone INTEGER NOT NULL DEFAULT 0;
        """,
        // 5: learning from feedback. Which examples a decision used; state and score at the time of each mark.
        """
        ALTER TABLE decisions ADD COLUMN example_ids TEXT;
        ALTER TABLE feedback ADD COLUMN focus_state TEXT;
        ALTER TABLE feedback ADD COLUMN focus_score REAL;
        """,
        // 6: per-day aggregates (counts and timings, no content) so stats outlive the retention window.
        """
        CREATE TABLE daily_stats (
            day TEXT PRIMARY KEY,
            json TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        """,
    ]

    public var schemaVersion: Int { (try? queue.sync { try scalarInt("PRAGMA user_version") }) ?? 0 }

    private func migrate() throws {
        try queue.sync {
            let current = try scalarInt("PRAGMA user_version")
            for (i, sql) in Self.migrations.enumerated() where i + 1 > current {
                try execLocked("BEGIN")
                do {
                    try execLocked(sql)
                    try execLocked("PRAGMA user_version = \(i + 1)")
                    try execLocked("COMMIT")
                } catch {
                    try? execLocked("ROLLBACK")
                    throw error
                }
            }
        }
    }

    deinit { sqlite3_close(db) }

    // MARK: writes

    @discardableResult
    public func record(_ n: NotificationItem, decision d: Decision, context: ContextSnapshot?, mode: OperatingMode = .active,
                       dismissed: Bool? = nil, totalMs: Int? = nil, at date: Date = Date()) throws -> Int64 {
        let status: NotificationStatus = d.action == .show ? .shown : (mode == .active ? .held : .wouldHold)
        return try queue.sync {
            try execLocked("BEGIN")
            do {
                try run("""
                INSERT OR REPLACE INTO notifications (id, banner_id, received_at, source_app, app, title, subtitle, body,
                    time_sensitive, status, from_iphone) VALUES (?,?,?,?,?,?,?,?,?,?,?)
                """, [n.id.uuidString, n.bannerID, n.receivedAt.timeIntervalSince1970, n.sourceApp, n.app, n.title,
                      n.subtitle, n.body, n.timeSensitive ? 1 : 0, status.rawValue, n.fromIPhone ? 1 : 0])
                let ctx = context.flatMap { try? String(decoding: JSONEncoder().encode($0), as: UTF8.self) }
                try run("""
                INSERT INTO decisions (notification_id, decided_at, action, importance, reason, source, provider, model,
                    latency_ms, context_json, mode, dismissed, total_ms, focus_state, focus_score, threshold, related, threshold_band, example_ids)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                """, [n.id.uuidString, date.timeIntervalSince1970, d.action.rawValue, d.importance, d.reason,
                      d.source.rawValue, d.provider, d.model, d.latencyMs, ctx, mode.rawValue,
                      dismissed.map { $0 ? 1 : 0 }, totalMs, d.focusState?.rawValue, d.focusScore, d.threshold,
                      d.related ? 1 : 0, d.thresholdBand?.rawValue,
                      d.exampleIDs.isEmpty ? nil : d.exampleIDs.map(String.init).joined(separator: ",")])
                let id = sqlite3_last_insert_rowid(db)
                try execLocked("COMMIT")
                return id
            } catch {
                try? execLocked("ROLLBACK")
                throw error
            }
        }
    }

    public func setStatus(notificationID: UUID, _ status: NotificationStatus, at date: Date = Date()) throws {
        try queue.sync {
            try run("UPDATE notifications SET status = ?, released_at = ? WHERE id = ?",
                    [status.rawValue, status == .released ? date.timeIntervalSince1970 : nil, notificationID.uuidString])
        }
    }

    /// Store a right (+1) or wrong (-1) mark with the state and score the decision was made in; nil clears it.
    public func setFeedback(decisionID: Int64, rating: Int?, at date: Date = Date()) throws {
        try queue.sync {
            if let rating {
                try run("""
                INSERT OR REPLACE INTO feedback (decision_id, rating, created_at, focus_state, focus_score)
                SELECT ?, ?, ?, focus_state, focus_score FROM decisions WHERE id = ?
                """, [decisionID, rating, date.timeIntervalSince1970, decisionID])
            } else {
                try run("DELETE FROM feedback WHERE decision_id = ?", [decisionID])
            }
        }
    }

    /// Deletes notifications (and their decisions and feedback) older than `days`.
    @discardableResult
    public func purge(olderThanDays days: Int, now: Date = Date()) throws -> Int {
        // Keep the per-day aggregates for everything about to be deleted.
        try refreshDailyStats(from: now.addingTimeInterval(-Double(days + 2) * 86_400), to: now)
        return try queue.sync {
            try run("DELETE FROM domain_labels WHERE labeled_at < ?",
                    [now.addingTimeInterval(-Double(DomainLabeler.cacheDays) * 86_400).timeIntervalSince1970])
            try run("DELETE FROM notifications WHERE received_at < ?",
                    [now.addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970])
            return Int(sqlite3_changes(db))
        }
    }

    public func setDomainLabel(_ domain: String, _ label: ActivityCategory, at date: Date = Date()) throws {
        try queue.sync {
            try run("INSERT OR REPLACE INTO domain_labels (domain, label, labeled_at) VALUES (?,?,?)",
                    [domain, label.rawValue, date.timeIntervalSince1970])
        }
    }

    public func domainLabels() throws -> [(domain: String, label: ActivityCategory, labeledAt: Date)] {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT domain, label, labeled_at FROM domain_labels", -1, &stmt, nil) == SQLITE_OK else { throw err() }
            defer { sqlite3_finalize(stmt) }
            var out: [(String, ActivityCategory, Date)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let l = ActivityCategory(rawValue: text(stmt!, 1)) {
                    out.append((text(stmt!, 0), l, Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))))
                }
            }
            return out
        }
    }

    public func recordDigest(kind: DigestSchedule.Kind, itemCount: Int, at date: Date = Date()) throws {
        try queue.sync {
            try run("INSERT INTO digest_deliveries (delivered_at, kind, item_count) VALUES (?,?,?)",
                    [date.timeIntervalSince1970, kind.rawValue, itemCount])
        }
    }

    public func lastDigest() throws -> Date? {
        try queue.sync {
            let v = try scalarDouble("SELECT MAX(delivered_at) FROM digest_deliveries")
            return v.map { Date(timeIntervalSince1970: $0) }
        }
    }

    /// Held notifications received after `date`.
    public func heldCount(since date: Date) throws -> Int {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM notifications WHERE status = 'held' AND received_at > ?", -1, &stmt, nil) == SQLITE_OK else { throw err() }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, date.timeIntervalSince1970)
            return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
        }
    }

    /// Every decision (latest per notification) received in [from, to).
    public func decisions(from: Date, to: Date) throws -> [StoredDecision] {
        try decisions(where: "n.received_at >= \(from.timeIntervalSince1970) AND n.received_at < \(to.timeIntervalSince1970)", limit: 100_000)
    }

    /// Recomputes the daily aggregates for the days touched by [from, to) and saves them.
    public func refreshDailyStats(from: Date, to: Date, calendar: Calendar = .current) throws {
        let days = StatsBuilder.daily(try decisions(from: from, to: to), calendar: calendar)
        try queue.sync {
            for d in days {
                let json = String(decoding: try JSONEncoder().encode(d.summary), as: UTF8.self)
                try run("INSERT OR REPLACE INTO daily_stats (day, json, updated_at) VALUES (?,?,?)",
                        [d.day, json, Date().timeIntervalSince1970])
            }
        }
    }

    public func dailyStats() throws -> [DailyStats] {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT day, json FROM daily_stats ORDER BY day", -1, &stmt, nil) == SQLITE_OK else { throw err() }
            defer { sqlite3_finalize(stmt) }
            var out: [DailyStats] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let s = try? JSONDecoder().decode(StatsSummary.self, from: Data(text(stmt!, 1).utf8)) {
                    out.append(DailyStats(day: text(stmt!, 0), summary: s))
                }
            }
            return out
        }
    }

    // MARK: reads

    public func held() throws -> [StoredDecision] { try decisions(where: "n.status = 'held'", limit: 500) }
    public func recent(limit: Int = 200) throws -> [StoredDecision] { try decisions(where: "1=1", limit: limit) }
    public func decisions(_ filter: DecisionFilter, limit: Int = 500) throws -> [StoredDecision] {
        try decisions(where: filter.sql, limit: limit)
    }
    /// Decisions the user marked, newest first.
    public func reviewed(limit: Int = 300) throws -> [StoredDecision] { try decisions(where: "f.rating IS NOT NULL", limit: limit) }
    public func decisions(ids: [Int64]) throws -> [StoredDecision] {
        guard !ids.isEmpty else { return [] }
        return try decisions(where: "d.id IN (\(ids.map(String.init).joined(separator: ",")))", limit: ids.count, latestOnly: false)
    }
    /// State and score stored with a mark (nil if unmarked).
    public func feedbackContext(decisionID: Int64) throws -> (state: FocusState?, score: Double?)? {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT focus_state, focus_score FROM feedback WHERE decision_id = ?", -1, &stmt, nil) == SQLITE_OK else { throw err() }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, decisionID)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return (optText(stmt!, 0).flatMap(FocusState.init(rawValue:)),
                    sqlite3_column_type(stmt, 1) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 1))
        }
    }
    /// Apps seen in the retention window, most frequent first, with counts.
    public func appCounts() throws -> [(app: String, count: Int)] {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT app, COUNT(*) FROM notifications GROUP BY app ORDER BY 2 DESC", -1, &stmt, nil) == SQLITE_OK else { throw err() }
            defer { sqlite3_finalize(stmt) }
            var out: [(String, Int)] = []
            while sqlite3_step(stmt) == SQLITE_ROW { out.append((text(stmt!, 0), Int(sqlite3_column_int64(stmt, 1)))) }
            return out
        }
    }

    public func heldCount() throws -> Int {
        try queue.sync { try scalarInt("SELECT COUNT(*) FROM notifications WHERE status = 'held'") }
    }

    private func decisions(where clause: String, limit: Int, latestOnly: Bool = true) throws -> [StoredDecision] {
        try queue.sync {
            let sql = """
            SELECT d.id, n.id, n.banner_id, n.received_at, n.source_app, n.app, n.title, n.subtitle, n.body,
                   n.time_sensitive, n.status, d.decided_at, d.action, d.importance, d.reason, d.source, d.provider,
                   d.model, d.latency_ms, d.context_json, f.rating, d.mode, d.dismissed, d.total_ms,
                   d.focus_state, d.focus_score, d.threshold, d.related, d.threshold_band, n.from_iphone, d.example_ids
            FROM decisions d JOIN notifications n ON n.id = d.notification_id
            LEFT JOIN feedback f ON f.decision_id = d.id
            WHERE \(clause)\(latestOnly ? " AND d.id = (SELECT MAX(id) FROM decisions WHERE notification_id = n.id)" : "")
            ORDER BY d.decided_at DESC LIMIT \(limit)
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw err() }
            defer { sqlite3_finalize(stmt) }
            var out: [StoredDecision] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let s = stmt!
                let n = NotificationItem(id: UUID(uuidString: text(s, 1)) ?? UUID(),
                                         receivedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 3)),
                                         sourceApp: text(s, 4), app: text(s, 5), title: text(s, 6), subtitle: text(s, 7),
                                         body: text(s, 8), timeSensitive: sqlite3_column_int(s, 9) != 0,
                                         bannerID: text(s, 2), fromIPhone: optInt(s, 29) == 1)
                var d = Decision(action: Action(rawValue: text(s, 12)) ?? .show,
                                 importance: sqlite3_column_type(s, 13) == SQLITE_NULL ? nil : Int(sqlite3_column_int(s, 13)),
                                 reason: text(s, 14), source: DecisionSource(rawValue: text(s, 15)) ?? .fallback,
                                 provider: optText(s, 16), model: optText(s, 17), latencyMs: Int(sqlite3_column_int(s, 18)),
                                 focusState: optText(s, 24).flatMap(FocusState.init(rawValue:)),
                                 focusScore: sqlite3_column_type(s, 25) == SQLITE_NULL ? nil : sqlite3_column_double(s, 25),
                                 threshold: optInt(s, 26),
                                 thresholdBand: optText(s, 28).flatMap(Thresholds.Band.init(rawValue:)),
                                 related: optInt(s, 27) == 1)
                d.exampleIDs = (optText(s, 30) ?? "").split(separator: ",").compactMap { Int64($0) }
                let ctx = optText(s, 19).flatMap { try? JSONDecoder().decode(ContextSnapshot.self, from: Data($0.utf8)) }
                out.append(StoredDecision(id: sqlite3_column_int64(s, 0), notification: n,
                                          status: NotificationStatus(rawValue: text(s, 10)) ?? .shown, decision: d,
                                          decidedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 11)),
                                          context: ctx,
                                          feedback: optInt(s, 20),
                                          mode: OperatingMode(rawValue: text(s, 21)) ?? .active,
                                          dismissed: optInt(s, 22).map { $0 != 0 },
                                          totalMs: optInt(s, 23)))
            }
            return out
        }
    }

    // MARK: sqlite helpers (call only on `queue`)

    private func exec(_ sql: String) throws { try queue.sync { try execLocked(sql) } }
    private func execLocked(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw err() }
    }
    private func err() -> StoreError { StoreError.sqlite(String(cString: sqlite3_errmsg(db))) }

    private func run(_ sql: String, _ params: [Any?]) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw err() }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case nil: sqlite3_bind_null(stmt, idx)
            case let v as Int: sqlite3_bind_int64(stmt, idx, Int64(v))
            case let v as Int64: sqlite3_bind_int64(stmt, idx, v)
            case let v as Double: sqlite3_bind_double(stmt, idx, v)
            case let v as String: sqlite3_bind_text(stmt, idx, v, -1, Self.SQLITE_TRANSIENT)
            default: sqlite3_bind_text(stmt, idx, "\(p!)", -1, Self.SQLITE_TRANSIENT)
            }
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw err() }
    }

    private func scalarDouble(_ sql: String) throws -> Double? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw err() }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, sqlite3_column_type(stmt, 0) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, 0)
    }

    private func scalarInt(_ sql: String) throws -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw err() }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    private func text(_ s: OpaquePointer, _ i: Int32) -> String { optText(s, i) ?? "" }
    private func optInt(_ s: OpaquePointer, _ i: Int32) -> Int? {
        sqlite3_column_type(s, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, i))
    }
    private func optText(_ s: OpaquePointer, _ i: Int32) -> String? {
        guard let c = sqlite3_column_text(s, i) else { return nil }
        return String(cString: c)
    }
}
