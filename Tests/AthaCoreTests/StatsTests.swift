import XCTest
@testable import AthaCore

final class StatsTests: XCTestCase {
    func row(_ action: Action, mode: OperatingMode = .active, status: NotificationStatus? = nil, mark: Int? = nil,
             dismissed: Bool? = nil, ms: Int = 900, source: DecisionSource = .classifier, app: String = "Slack",
             at date: Date = Date()) -> StoredDecision {
        let st = status ?? (action == .show ? .shown : mode == .active ? .held : .wouldHold)
        return StoredDecision(id: 1, notification: NotificationItem(receivedAt: date, sourceApp: app, app: app, title: "SECRET TITLE", body: "secret body"),
                              status: st, decision: Decision(action: action, importance: 3, reason: "secret reason", source: source, focusState: .deepFocus),
                              decidedAt: date, context: nil, feedback: mark, mode: mode, dismissed: dismissed, totalMs: ms)
    }

    func testCountsAndRates() {
        var s = StatsSummary()
        [row(.show, mark: 1, ms: 100),
         row(.show, mark: -1, ms: 200, source: .fallback),
         row(.hold, mark: 1, dismissed: true, ms: 800),
         row(.hold, mark: -1, dismissed: true, ms: 1000),
         row(.hold, status: .released, dismissed: true, ms: 1200),
         row(.hold, dismissed: false, ms: 1500),
         row(.hold, mode: .shadow, mark: 1, ms: 700)].forEach { s.add($0) }
        XCTAssertEqual(s.seen, 7)
        XCTAssertEqual(s.shown, 2)
        XCTAssertEqual(s.held, 4)
        XCTAssertEqual(s.wouldHold, 1)
        XCTAssertEqual(s.markedWrong, 2); XCTAssertEqual(s.wrongHolds, 1); XCTAssertEqual(s.wrongShows, 1)
        XCTAssertEqual(s.holdAgreement!, 2.0 / 3.0, accuracy: 0.001, "2 of 3 reviewed holds agreed")
        XCTAssertEqual(s.interruptionsAvoided, 2, "dismissed and not released")
        XCTAssertEqual(s.wouldHaveAvoided, 1)
        XCTAssertEqual(s.dismissFailures, 1)
        XCTAssertEqual(s.fallbacks, 1)
        XCTAssertEqual(s.released, 1)
        XCTAssertEqual(s.dismissalMs.sorted(), [800, 1000, 1200])
        XCTAssertEqual(s.medianDismissalMs, 1000)
        XCTAssertEqual(s.p90DismissalMs, 1200)
        XCTAssertEqual(s.heldByApp["Slack"], 5)
        XCTAssertNil(StatsSummary().holdAgreement)
    }

    func testWeekHasSevenDaysAndTotals() {
        let cal = Calendar.current
        let today = Date()
        let rows = [row(.hold, dismissed: true, at: today), row(.show, at: cal.date(byAdding: .day, value: -2, to: today)!),
                    row(.show, at: cal.date(byAdding: .day, value: -20, to: today)!)]
        let week = StatsBuilder.week(ending: today, from: StatsBuilder.daily(rows))
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.last?.day, StatsBuilder.dayKey(today))
        XCTAssertEqual(StatsBuilder.total(week).seen, 2, "the 20-day-old row is outside the week")
    }

    func testExportHasNoContent() throws {
        let days = StatsBuilder.daily([row(.hold, mark: -1, dismissed: true), row(.show)])
        let json = String(decoding: try StatsBuilder.exportJSON(days), as: UTF8.self)
        XCTAssertTrue(json.contains("\"interruptionsAvoided\""))
        XCTAssertTrue(json.contains("\"hold_agreement\""))
        for secret in ["SECRET TITLE", "secret body", "secret reason"] { XCTAssertFalse(json.contains(secret)) }
    }

    func testDailyStatsSurviveRetentionPurge() throws {
        let store = try Store(path: ":memory:")
        let old = Date().addingTimeInterval(-8 * 86_400)
        let n = NotificationItem(receivedAt: old, sourceApp: "Mail", app: "Mail", title: "t", body: "b")
        try store.record(n, decision: Decision(action: .hold, importance: 1, reason: "r", source: .classifier), context: nil,
                         mode: .active, dismissed: true, totalMs: 700)
        XCTAssertEqual(try store.purge(olderThanDays: 7), 1)
        XCTAssertTrue(try store.recent().isEmpty, "details are gone")
        let day = try XCTUnwrap(try store.dailyStats().first { $0.day == StatsBuilder.dayKey(old) })
        XCTAssertEqual(day.summary.held, 1, "but the day's counts remain")
        XCTAssertEqual(day.summary.dismissalMs, [700])
    }
}
