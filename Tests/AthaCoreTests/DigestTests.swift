import XCTest
@testable import AthaCore

final class DigestScheduleTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Chicago")!; return c }()
    func at(_ h: Int, _ m: Int, day: Int = 3) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }
    let s = DigestSchedule()

    func testSlotsFireOnceAfterTheirTime() {
        XCTAssertNil(s.due(now: at(11, 59), lastDelivery: at(8, 31), calendar: cal))
        XCTAssertEqual(s.due(now: at(12, 0), lastDelivery: at(8, 31), calendar: cal), .scheduled)
        XCTAssertNil(s.due(now: at(12, 5), lastDelivery: at(12, 0), calendar: cal), "already delivered")
        XCTAssertEqual(s.due(now: at(17, 1), lastDelivery: at(12, 0), calendar: cal), .scheduled)
    }

    func testMorningBriefCoversOvernight() {
        XCTAssertEqual(s.due(now: at(8, 30), lastDelivery: at(17, 0, day: 2), calendar: cal), .morning)
        XCTAssertNil(s.due(now: at(8, 29), lastDelivery: at(17, 0, day: 2), calendar: cal))
    }

    func testMissedSlotsWhileAsleepDeliverOnceOnWake() {
        // Asleep from 11:00 to 18:00: one delivery on wake, not two.
        XCTAssertEqual(s.due(now: at(18, 0), lastDelivery: at(11, 0), calendar: cal), .scheduled)
        XCTAssertNil(s.due(now: at(18, 1), lastDelivery: at(18, 0), calendar: cal))
    }

    func testCustomTimesAndBadInput() {
        var c = DigestSchedule(); c.times = ["9:15", "25:00", "nonsense"]; c.morningBrief = nil
        XCTAssertEqual(c.due(now: at(9, 15), lastDelivery: at(8, 0), calendar: cal), .scheduled)
        XCTAssertNil(c.due(now: at(23, 0), lastDelivery: at(9, 15), calendar: cal), "invalid times are ignored")
    }
}

final class DigestBuilderTests: XCTestCase {
    func held(_ app: String, _ title: String, _ importance: Int, minutesAgo: Double) -> StoredDecision {
        StoredDecision(id: Int64.random(in: 1...1_000_000),
                       notification: NotificationItem(receivedAt: Date().addingTimeInterval(-minutesAgo * 60), sourceApp: app, app: app,
                                                      title: title, body: "b"),
                       status: .held, decision: Decision(action: .hold, importance: importance, reason: "r", source: .classifier),
                       decidedAt: Date(), context: nil, feedback: nil, mode: .active, dismissed: true, totalMs: 900)
    }

    func testGroupsByThreadAndRanksByImportance() {
        let items = [held("Slack", "Priya", 7, minutesAgo: 30), held("Slack", "Priya", 5, minutesAgo: 10),
                     held("Slack", "#random", 2, minutesAgo: 1), held("Mail", "Newsletter", 1, minutesAgo: 2),
                     held("Messages", "Dana", 7, minutesAgo: 5)]
        let g = DigestBuilder.groups(items)
        XCTAssertEqual(g.map(\.id), ["Messages|Dana", "Slack|Priya", "Slack|#random", "Mail|Newsletter"],
                       "importance first, then the more recent group")
        XCTAssertEqual(g[1].items.map(\.decision.importance), [7, 5])
    }

    func testFallbackBuckets() {
        let items = [held("A", "x", 8, minutesAgo: 1), held("B", "y", 4, minutesAgo: 1), held("C", "z", 1, minutesAgo: 1)]
        let s = DigestSummarizer.fallback(items)
        XCTAssertEqual(s.needsDecision.count, 1); XCTAssertEqual(s.informational.count, 1); XCTAssertEqual(s.ignore.count, 1)
        XCTAssertFalse(s.fromModel)
    }

    func testModelSummaryParsingAndLeftovers() async {
        let items = [held("Slack", "Priya", 7, minutesAgo: 1), held("Shop", "Sale", 1, minutesAgo: 1), held("GitHub", "CI", 5, minutesAgo: 1)]
        let mock = MockProvider(json: #"{"summary":"Priya needs a review.","needs_decision":[1,1,9],"informational":[],"ignore":[2]}"#)
        let s = await DigestSummarizer.summarize(items, provider: mock)
        XCTAssertTrue(s.fromModel)
        XCTAssertEqual(s.headline, "Priya needs a review.")
        XCTAssertEqual(s.needsDecision, [items[0].notification.id], "duplicates and out-of-range numbers are dropped")
        XCTAssertEqual(s.ignore, [items[1].notification.id])
        XCTAssertEqual(s.informational, [items[2].notification.id], "item the model skipped falls back to its importance bucket")
        XCTAssertTrue(mock.lastUser!.contains("1. [Slack] Priya"))
    }

    func testGuardrailsOverrideLooseBuckets() async {
        let items = [held("Slack", "Priya", 7, minutesAgo: 1), held("Shop", "Sale", 1, minutesAgo: 1), held("GitHub", "CI", 4, minutesAgo: 1)]
        let mock = MockProvider(json: #"{"summary":"s","needs_decision":[1,3],"informational":[2],"ignore":[]}"#)
        let s = await DigestSummarizer.summarize(items, provider: mock)
        XCTAssertEqual(s.needsDecision, [items[0].notification.id])
        XCTAssertEqual(s.informational, [items[2].notification.id], "importance 4 is not a decision")
        XCTAssertEqual(s.ignore, [items[1].notification.id], "junk is always ignorable")
    }

    func testBadModelOutputFallsBack() async {
        let items = [held("Slack", "Priya", 7, minutesAgo: 1)]
        let s = await DigestSummarizer.summarize(items, provider: MockProvider(json: "Here is your digest!"))
        XCTAssertFalse(s.fromModel)
        XCTAssertEqual(s.needsDecision.count, 1)
    }

    func testDeliveryBookkeeping() throws {
        let store = try Store(path: ":memory:")
        XCTAssertNil(try store.lastDigest())
        let n = NotificationItem(sourceApp: "Mail", app: "Mail", title: "t", body: "b")
        try store.record(n, decision: Decision(action: .hold, importance: 2, reason: "r", source: .classifier), context: nil)
        XCTAssertEqual(try store.heldCount(since: .distantPast), 1)
        try store.recordDigest(kind: .scheduled, itemCount: 1)
        XCTAssertNotNil(try store.lastDigest())
        XCTAssertEqual(try store.heldCount(since: try store.lastDigest()!), 0)
        try store.setStatus(notificationID: n.id, .opened)
        XCTAssertEqual(try store.heldCount(), 0, "opened items leave the digest")
    }
}
