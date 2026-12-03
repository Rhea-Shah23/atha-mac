import XCTest
@testable import AthaCore

final class FeedbackTests: XCTestCase {
    let now = Date()
    var nextID: Int64 = 1
    func reviewed(_ app: String, _ body: String, action: Action, mark: Int?, daysAgo: Double = 0, state: FocusState = .deepFocus,
                  band: Thresholds.Band = .high, source: DecisionSource = .classifier, importance: Int = 6) -> StoredDecision {
        nextID += 1
        return StoredDecision(id: nextID, notification: NotificationItem(sourceApp: app, app: app, title: "", body: body),
                              status: action == .hold ? .wouldHold : .shown,
                              decision: Decision(action: action, importance: importance, reason: "r", source: source, focusState: state,
                                                 focusScore: 0.8, threshold: 8, thresholdBand: band),
                              decidedAt: now.addingTimeInterval(-daysAgo * 86_400), context: nil, feedback: mark,
                              mode: .shadow, dismissed: nil, totalMs: 900)
    }

    func testSelectionPrefersSameAppRecentAndCorrections() {
        let pool = [reviewed("Mail", "old mail", action: .hold, mark: 1, daysAgo: 10),
                    reviewed("Slack", "dm 1", action: .hold, mark: -1, daysAgo: 1),
                    reviewed("Slack", "dm 2", action: .show, mark: 1, daysAgo: 0.1),
                    reviewed("Slack", "unmarked", action: .hold, mark: nil),
                    reviewed("Slack", "rule", action: .show, mark: 1, source: .rule),
                    reviewed("Discord", "recent other app", action: .hold, mark: 1, daysAgo: 0),
                    reviewed("Slack", "dm 3", action: .hold, mark: 1, daysAgo: 6)]
        let n = NotificationItem(sourceApp: "Slack", app: "Slack", title: "", body: "new")
        let picked = FeedbackExamples.select(for: n, state: .deepFocus, from: pool, now: now)
        XCTAssertEqual(picked.count, 4)
        XCTAssertEqual(Array(picked.map(\.notification.body).prefix(3)).sorted(), ["dm 1", "dm 2", "dm 3"], "same app first")
        XCTAssertFalse(picked.contains { $0.notification.body == "unmarked" || $0.notification.body == "rule" })
        XCTAssertEqual(picked[0].notification.body, "dm 1", "a recent correction from the same app ranks first")
    }

    func testPromptSectionStatesWhatHappenedAndWhatTheUserSaid() {
        let s = FeedbackExamples.promptSection([reviewed("Slack", "can you review?", action: .hold, mark: -1),
                                                reviewed("Shop", "sale", action: .hold, mark: 1, importance: 1)])!
        XCTAssertTrue(s.contains("- [Slack] can you review? -> 8"), "a wrong hold should have reached the threshold")
        XCTAssertTrue(s.contains("- [Shop] sale -> 1"), "a confirmed hold keeps its importance")
        XCTAssertNil(FeedbackExamples.promptSection([]))
    }

    func testPipelineUsesAndRecordsExamples() async throws {
        let mock = MockProvider(json: #"{"action":"show","importance":8,"reason":"x"}"#)
        let ex = [reviewed("Slack", "can you review?", action: .hold, mark: -1)]
        var ctx = ContextSnapshot(); ctx.focusState = .deepFocus; ctx.focusScore = 0.8
        let d = await DecisionPipeline(settings: AppSettings(), provider: mock)
            .decide(NotificationItem(sourceApp: "Slack", app: "Slack", title: "", body: "new"), context: ctx, examples: ex)
        XCTAssertEqual(d.exampleIDs, ex.map(\.id))
        XCTAssertTrue(mock.lastUser!.hasPrefix("Calibration from this person's own reviews"))

        let store = try Store(path: ":memory:")
        let n = NotificationItem(sourceApp: "Slack", app: "Slack", title: "", body: "new")
        let id = try store.record(n, decision: d, context: ctx, mode: .shadow)
        XCTAssertEqual(try store.recent().first?.decision.exampleIDs, ex.map(\.id))
        try store.setFeedback(decisionID: id, rating: -1)
        let mc = try XCTUnwrap(try store.feedbackContext(decisionID: id))
        XCTAssertEqual(mc.state, .deepFocus, "state recorded with the mark")
        XCTAssertEqual(mc.score!, 0.8, accuracy: 0.001)
        XCTAssertEqual(try store.reviewed().count, 1)
    }

    func testTargetImportance() {
        XCTAssertEqual(FeedbackExamples.targetImportance(reviewed("A", "x", action: .hold, mark: -1, importance: 3)), 8)
        XCTAssertEqual(FeedbackExamples.targetImportance(reviewed("A", "x", action: .hold, mark: -1, importance: 9)), 10)
        XCTAssertEqual(FeedbackExamples.targetImportance(reviewed("A", "x", action: .show, mark: -1, importance: 9)), 7)
        XCTAssertEqual(FeedbackExamples.targetImportance(reviewed("A", "x", action: .show, mark: 1, importance: 5)), 8)
        XCTAssertNil(FeedbackExamples.targetImportance(reviewed("A", "x", action: .show, mark: nil)))
    }

    func testSuggestionsNeedEnoughMarksAndAClearDirection() {
        let t = Thresholds()
        var pool = (0..<6).map { _ in reviewed("Slack", "x", action: .hold, mark: -1) }
        XCTAssertTrue(ThresholdAdvisor.suggestions(from: pool, thresholds: t, now: now).isEmpty, "6 marks is not enough yet")
        pool += [reviewed("Mail", "y", action: .hold, mark: 1), reviewed("Mail", "z", action: .show, mark: 1)]
        let s = ThresholdAdvisor.suggestions(from: pool, thresholds: t, now: now)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].band, .high)
        XCTAssertEqual(s[0].suggested, 7)
        XCTAssertEqual(s[0].message, "You marked 6 holds wrong in Deep focus (threshold 8). Lower it to 7?")
        XCTAssertEqual(t.high, 8, "never changes anything by itself")

        let mixed = (0..<5).map { _ in reviewed("Slack", "x", action: .hold, mark: -1) } + (0..<4).map { _ in reviewed("Slack", "x", action: .show, mark: -1) }
        XCTAssertTrue(ThresholdAdvisor.suggestions(from: mixed, thresholds: t, now: now).isEmpty, "no clear direction")

        let tooEager = (0..<6).map { _ in reviewed("Shop", "x", action: .show, mark: -1, state: .leisure, band: .leisure) }
            + (0..<3).map { _ in reviewed("Shop", "y", action: .hold, mark: 1, state: .leisure, band: .leisure) }
        XCTAssertEqual(ThresholdAdvisor.suggestions(from: tooEager, thresholds: t, now: now).first?.suggested, 4)

        let old = (0..<10).map { _ in reviewed("Slack", "x", action: .hold, mark: -1, daysAgo: 20) }
        XCTAssertTrue(ThresholdAdvisor.suggestions(from: old, thresholds: t, now: now).isEmpty, "only the last two weeks")
    }
}
