import SQLite3
import XCTest
@testable import AthaCore

final class StoreTests: XCTestCase {
    func item(_ app: String, _ body: String, at date: Date = Date()) -> NotificationItem {
        NotificationItem(receivedAt: date, sourceApp: app, app: app, title: "t", body: body, bannerID: UUID().uuidString)
    }

    func testRecordHeldReleaseAndFeedback() throws {
        let store = try Store(path: ":memory:")
        let a = item("Mail", "newsletter"), b = item("Slack", "hi")
        let ctx = ContextSnapshot(frontmostApp: "Xcode", meetingApp: "Zoom")
        let da = try store.record(a, decision: Decision(action: .hold, importance: 2, reason: "promo", source: .classifier,
                                                         provider: "mock", model: "m", latencyMs: 300), context: ctx)
        try store.record(b, decision: Decision(action: .show, reason: "VIP match: x", source: .rule), context: nil)

        XCTAssertEqual(try store.heldCount(), 1)
        let held = try store.held()
        XCTAssertEqual(held.map(\.notification.id), [a.id])
        XCTAssertEqual(held[0].decision.reason, "promo")
        XCTAssertEqual(held[0].decision.importance, 2)
        XCTAssertEqual(held[0].context?.meetingApp, "Zoom")
        XCTAssertEqual(try store.recent().count, 2)

        try store.setFeedback(decisionID: da, rating: -1)
        XCTAssertEqual(try store.held()[0].feedback, -1)
        try store.setFeedback(decisionID: da, rating: 1)
        XCTAssertEqual(try store.held()[0].feedback, 1)
        try store.setFeedback(decisionID: da, rating: nil)
        XCTAssertNil(try store.held()[0].feedback)

        try store.setStatus(notificationID: a.id, .released)
        XCTAssertEqual(try store.heldCount(), 0)
        XCTAssertEqual(try store.recent().first { $0.notification.id == a.id }?.status, .released)
    }

    func testRetentionPurgeCascades() throws {
        let store = try Store(path: ":memory:")
        let old = item("Mail", "old", at: Date().addingTimeInterval(-8 * 86_400))
        let fresh = item("Mail", "fresh")
        let d = try store.record(old, decision: Decision(action: .hold, reason: "x", source: .fastPath), context: nil)
        try store.setFeedback(decisionID: d, rating: 1)
        try store.record(fresh, decision: Decision(action: .hold, reason: "x", source: .fastPath), context: nil)
        XCTAssertEqual(try store.purge(olderThanDays: 7), 1)
        XCTAssertEqual(try store.recent().map(\.notification.body), ["fresh"])
    }

    func testMigrationsUpgradeAV0DatabaseAndScrubWindowTitles() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("atha-migrate-\(UUID()).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        // The schema exactly as the MVP shipped it, with a row that still carries a window title.
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        XCTAssertEqual(sqlite3_exec(db, """
            CREATE TABLE notifications (id TEXT PRIMARY KEY, banner_id TEXT NOT NULL, received_at REAL NOT NULL,
              source_app TEXT NOT NULL, app TEXT NOT NULL, title TEXT NOT NULL, subtitle TEXT NOT NULL, body TEXT NOT NULL,
              time_sensitive INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL, released_at REAL);
            CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, notification_id TEXT NOT NULL REFERENCES notifications(id) ON DELETE CASCADE,
              decided_at REAL NOT NULL, action TEXT NOT NULL, importance INTEGER, reason TEXT NOT NULL, source TEXT NOT NULL,
              provider TEXT, model TEXT, latency_ms INTEGER NOT NULL, context_json TEXT);
            CREATE TABLE feedback (decision_id INTEGER PRIMARY KEY REFERENCES decisions(id) ON DELETE CASCADE,
              rating INTEGER NOT NULL CHECK (rating IN (-1, 1)), created_at REAL NOT NULL);
            INSERT INTO notifications VALUES ('n1','b',0,'Chrome','Chrome','t','','b',0,'shown',NULL);
            INSERT INTO decisions (notification_id, decided_at, action, reason, source, latency_ms, context_json)
              VALUES ('n1', 0, 'show', 'r', 'classifier', 1, '{"frontmostApp":"Chrome","windowTitle":"Secret page","externalDisplays":0,"mirrored":false,"hasScreenshot":false,"overridden":false}');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let s = try Store(path: path)
        XCTAssertEqual(s.schemaVersion, Store.migrations.count)
        let row = try XCTUnwrap(s.recent().first)
        XCTAssertEqual(row.context?.frontmostApp, "Chrome")
        XCTAssertEqual(row.mode, .active, "pre-shadow decisions were made in active mode")

        sqlite3_open(path, &db)
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT context_json FROM decisions", -1, &stmt, nil)
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_ROW)
        let json = String(cString: sqlite3_column_text(stmt, 0))
        sqlite3_finalize(stmt); sqlite3_close(db)
        XCTAssertFalse(json.contains("windowTitle"))
        XCTAssertFalse(json.contains("Secret page"))

        // Reopening is a no-op.
        XCTAssertEqual(try Store(path: path).schemaVersion, Store.migrations.count)
    }

    func testSpecialCharactersRoundTrip() throws {
        let store = try Store(path: ":memory:")
        let n = item("Calendar, Inc", "émoji 🚀 'quotes' \"double\"; DROP TABLE notifications;")
        try store.record(n, decision: Decision(action: .hold, reason: "r", source: .classifier), context: nil)
        XCTAssertEqual(try store.held().first?.notification.body, n.body)
    }
}
