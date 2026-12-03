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

    func testSpecialCharactersRoundTrip() throws {
        let store = try Store(path: ":memory:")
        let n = item("Calendar, Inc", "émoji 🚀 'quotes' \"double\"; DROP TABLE notifications;")
        try store.record(n, decision: Decision(action: .hold, reason: "r", source: .classifier), context: nil)
        XCTAssertEqual(try store.held().first?.notification.body, n.body)
    }
}
