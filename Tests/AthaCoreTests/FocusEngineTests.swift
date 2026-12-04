import XCTest
@testable import AthaCore

/// Synthetic timelines, 2-second samples like the real sampler.
final class FocusEngineTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let vscode = "com.microsoft.VSCode"

    /// Feeds `seconds` of samples built by `make(i, time)`; returns every estimate.
    @discardableResult
    func run(_ e: FocusEngine, from start: Double, seconds: Double, override: FocusOverride? = nil,
             _ make: (Int, Date) -> ActivitySample) -> [FocusEstimate] {
        var out: [FocusEstimate] = []
        var i = 0
        var t = start
        while t < start + seconds {
            out.append(e.ingest(make(i, t0.addingTimeInterval(t)), override: override))
            i += 1; t += 2
        }
        return out
    }

    func coding(_ i: Int, _ t: Date) -> ActivitySample {
        // Typing in roughly 70% of samples, a scroll now and then.
        ActivitySample(time: t, frontmostBundleID: vscode, appCategory: .focus, secondsSinceInput: 1,
                       typed: i % 10 < 7, scrolled: i % 10 == 8)
    }

    func testLongVSCodeSessionRampsIntoDeepFocus() {
        let e = FocusEngine(start: t0)
        let est = run(e, from: 0, seconds: 15 * 60, coding)
        func score(atMinute m: Double) -> Double { est[Int(m * 30) - 1].score }
        XCTAssertEqual(est.last?.state, .deepFocus)
        XCTAssertLessThan(score(atMinute: 1), 0.7, "not deep yet after a minute")
        XCTAssertGreaterThan(score(atMinute: 1), 0.3)
        XCTAssertLessThan(score(atMinute: 4), score(atMinute: 8), "keeps building")
        // Crosses the deep-focus line (0.7) between 5 and 10 minutes.
        let crossing = est.firstIndex { $0.score > 0.7 }.map { Double($0 * 2) / 60 }
        XCTAssertNotNil(crossing)
        XCTAssertGreaterThanOrEqual(crossing!, 5)
        XCTAssertLessThanOrEqual(crossing!, 10)
        XCTAssertGreaterThan(est.last!.score, 0.85)
    }

    func testRapidTabSwitchingKeepsScoreLow() {
        let e = FocusEngine(start: t0)
        let domains: [(String, ActivityCategory)] = [("github.com", .focus), ("youtube.com", .leisure), ("x.com", .leisure), ("docs.google.com", .focus)]
        let est = run(e, from: 0, seconds: 10 * 60) { i, t in
            let (d, c) = domains[(i / 4) % domains.count] // a new tab every 8 seconds
            return ActivitySample(time: t, frontmostBundleID: "com.google.Chrome", appCategory: .neutral, tabDomain: d,
                                  tabCategory: c, secondsSinceInput: 1, typed: i % 5 == 0, scrolled: true)
        }
        XCTAssertLessThan(est.suffix(60).map(\.score).max()!, 0.3)
        // No activity lasts the 20 s hysteresis, so the label stays put, but the low score means the
        // permissive threshold applies: rapid switching never counts as deep focus for decisions.
        XCTAssertEqual(Thresholds().band(state: est.last?.state, score: est.last?.score), .low)
    }

    func testYouTubeScrollingIsLeisureNearZero() {
        let e = FocusEngine(start: t0)
        let est = run(e, from: 0, seconds: 5 * 60) { _, t in
            ActivitySample(time: t, frontmostBundleID: "com.google.Chrome", tabDomain: "youtube.com", tabCategory: .leisure,
                           secondsSinceInput: 1, scrolled: true)
        }
        XCTAssertEqual(est.last?.state, .leisure)
        XCTAssertLessThan(est.last!.score, 0.05)
    }

    func testMeetingStartingTakesOverAfterHysteresis() {
        let e = FocusEngine(start: t0)
        run(e, from: 0, seconds: 10 * 60, coding)
        XCTAssertEqual(e.estimate.state, .deepFocus)
        let est = run(e, from: 600, seconds: 60) { i, t in
            var s = self.coding(i, t); s.meeting = "Zoom"; s.micInUse = true; return s
        }
        XCTAssertEqual(est[0].candidate, .meetingOrPresenting)
        XCTAssertEqual(est[0].state, .deepFocus, "not yet: must hold 20 s")
        let switchedAt = est.firstIndex { $0.state == .meetingOrPresenting }!
        XCTAssertEqual(Double(switchedAt * 2), 20, accuracy: 2)
        XCTAssertEqual(est.last?.state, .meetingOrPresenting)
    }

    func testOverrideBeatsEstimateAndExpires() {
        let e = FocusEngine(start: t0)
        run(e, from: 0, seconds: 120) { _, t in
            ActivitySample(time: t, frontmostBundleID: "com.google.Chrome", tabDomain: "youtube.com", tabCategory: .leisure, secondsSinceInput: 1, scrolled: true)
        }
        let o = FocusOverride(kind: .focus, until: t0.addingTimeInterval(120 + 60))
        let during = run(e, from: 120, seconds: 60, override: o) { _, t in
            ActivitySample(time: t, frontmostBundleID: "com.google.Chrome", tabDomain: "youtube.com", tabCategory: .leisure, secondsSinceInput: 1, scrolled: true)
        }
        XCTAssertEqual(during[0].state, .deepFocus, "override applies immediately")
        XCTAssertEqual(during[0].score, 1)
        XCTAssertNotNil(during.last?.override)
        let after = run(e, from: 180, seconds: 60, override: o) { _, t in
            ActivitySample(time: t, frontmostBundleID: "com.google.Chrome", tabDomain: "youtube.com", tabCategory: .leisure, secondsSinceInput: 1, scrolled: true)
        }
        XCTAssertNil(after[0].override, "expired on its own")
        XCTAssertEqual(after.last?.state, .leisure, "back to the estimate after hysteresis")
        XCTAssertLessThan(after.last!.score, 0.5)
    }

    func testFreeOverride() {
        let e = FocusEngine(start: t0)
        run(e, from: 0, seconds: 10 * 60, coding)
        let est = e.ingest(coding(0, t0.addingTimeInterval(600)), override: FocusOverride(kind: .free, until: t0.addingTimeInterval(2400)))
        XCTAssertEqual(est.state, .leisure)
        XCTAssertEqual(est.score, 0)
    }

    func testHysteresisPreventsFlapping() {
        let e = FocusEngine(start: t0)
        run(e, from: 0, seconds: 120, coding)
        XCTAssertEqual(e.estimate.state, .deepFocus)
        // Alternate focus and leisure every 10 seconds for 5 minutes: never holds 20 s.
        let est = run(e, from: 120, seconds: 300) { i, t in
            (i / 5) % 2 == 0 ? self.coding(i, t)
                : ActivitySample(time: t, frontmostBundleID: "com.google.Chrome", tabDomain: "youtube.com", tabCategory: .leisure, secondsSinceInput: 1)
        }
        let changes = zip(est, est.dropFirst()).filter { $0.state != $1.state }.count
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(est.last?.state, .deepFocus)
    }

    func testIdleAfterNoInputAndResetsRamp() {
        let e = FocusEngine(start: t0)
        run(e, from: 0, seconds: 10 * 60, coding)
        let est = run(e, from: 600, seconds: 300) { i, t in
            ActivitySample(time: t, frontmostBundleID: self.vscode, appCategory: .focus, secondsSinceInput: Double(i * 2))
        }
        XCTAssertEqual(est.last?.state, .idle)
        XCTAssertLessThan(est.last!.score, 0.2)
        // Back at the keyboard: the ramp starts over.
        let back = run(e, from: 900, seconds: 60, coding)
        XCTAssertLessThan(back.last!.score, 0.7)
    }

    func testFullscreenVideoAndCalendarWithMicAreMeetings() {
        XCTAssertNotNil(ActivitySample(time: t0, fullscreenVideo: true).meetingSignal)
        XCTAssertNotNil(ActivitySample(time: t0, micInUse: true, calendarMeeting: true).meetingSignal)
        XCTAssertNil(ActivitySample(time: t0, calendarMeeting: true).meetingSignal, "a calendar entry alone is not enough")
    }

    func testScoringWeightsAreBounded() {
        let max = FocusScoring.raw(.init(category: .focus, dwellSeconds: 10_000, typingRatio: 1, scrollOnlyRatio: 0,
                                         switchesPerMinute: 0, focusBlock: true, macFocusOn: true)).score
        let min = FocusScoring.raw(.init(category: .leisure, dwellSeconds: 0, typingRatio: 0, scrollOnlyRatio: 1,
                                         switchesPerMinute: 30, focusBlock: false, macFocusOn: false)).score
        XCTAssertEqual(max, 1)
        XCTAssertEqual(min, 0)
    }
}

final class ThresholdTests: XCTestCase {
    let t = Thresholds()
    func testBands() {
        XCTAssertEqual(t.threshold(state: .deepFocus, score: 0.1).value, 3)
        XCTAssertEqual(t.threshold(state: .deepFocus, score: 0.5).value, 6)
        XCTAssertEqual(t.threshold(state: .deepFocus, score: 0.9).value, 8)
        XCTAssertEqual(t.threshold(state: .meetingOrPresenting, score: 0.1).value, 9)
        XCTAssertEqual(t.threshold(state: .leisure, score: 0.9).value, 3)
        XCTAssertEqual(t.threshold(state: .idle, score: nil).band, .leisure)
        XCTAssertEqual(t.threshold(state: nil, score: nil).band, .mid)
    }

    func ctx(_ state: FocusState, _ score: Double) -> ContextSnapshot {
        var c = ContextSnapshot(frontmostApp: "Code"); c.focusState = state; c.focusScore = score; return c
    }
    let dm = NotificationItem(sourceApp: "Slack", app: "Slack", title: "Priya", body: "Can you review the PR today?")

    func testSameImportanceShowsOrHoldsByFocus() async {
        let seven = MockProvider(json: #"{"action":"show","importance":7,"related_to_current_task":false,"reason":"Direct request."}"#)
        let p = DecisionPipeline(settings: AppSettings(), provider: seven)
        let low = await p.decide(dm, context: ctx(.neutral, 0.2))
        let deep = await p.decide(dm, context: ctx(.deepFocus, 0.85))
        let deepPrompt = seven.lastUser!
        let meeting = await p.decide(dm, context: ctx(.meetingOrPresenting, 1))
        XCTAssertEqual(low.action, .show)
        XCTAssertEqual(deep.action, .hold)
        XCTAssertEqual(meeting.action, .hold)
        XCTAssertEqual(deep.threshold, 8)
        XCTAssertEqual(deep.focusState, .deepFocus)
        XCTAssertEqual(deep.thresholdBand, .high)
        XCTAssertTrue(deep.reason.contains("7 < 8"))
        XCTAssertTrue(deepPrompt.contains("Activity state: DEEP_FOCUS"))
        XCTAssertFalse(deepPrompt.contains("Threshold"), "the model must not see the threshold (it anchors on it)")
        XCTAssertTrue(deepPrompt.contains("Focus score: 0.85"))
    }

    func testRelatedBoostCanTipTheBalance() async {
        let related = MockProvider(json: #"{"action":"show","importance":7,"related_to_current_task":true,"reason":"CI failure on the branch being edited."}"#)
        let d = await DecisionPipeline(settings: AppSettings(), provider: related).decide(dm, context: ctx(.deepFocus, 0.85))
        XCTAssertEqual(d.importance, 8)
        XCTAssertTrue(d.related)
        XCTAssertEqual(d.action, .show)
    }

    func testLeisureStillHoldsJunk() async {
        let junk = MockProvider(json: #"{"action":"hold","importance":1,"related_to_current_task":false,"reason":"Promotion."}"#)
        let d = await DecisionPipeline(settings: AppSettings(), provider: junk).decide(dm, context: ctx(.leisure, 0))
        XCTAssertEqual(d.action, .hold)
        let fyi = MockProvider(json: #"{"action":"hold","importance":4,"related_to_current_task":false,"reason":"FYI."}"#)
        let shown = await DecisionPipeline(settings: AppSettings(), provider: fyi).decide(dm, context: ctx(.leisure, 0))
        XCTAssertEqual(shown.action, .show)
    }

    func testMacFocusOnIsRespected() async {
        var c = ctx(.deepFocus, 0.9); c.macFocusOn = true
        let mock = MockProvider(json: #"{"action":"hold","importance":1,"reason":"x"}"#)
        let d = await DecisionPipeline(settings: AppSettings(), provider: mock).decide(dm, context: c)
        XCTAssertEqual(d.action, .show)
        XCTAssertEqual(mock.calls, 0)
    }
}

final class PrivacyTests: XCTestCase {
    func testDomainReductionKeepsHostOnly() {
        XCTAssertEqual(Categorizer.domain(fromURL: "https://www.github.com/org/secret-repo/pull/42?token=abc#frag", privateWindow: false), "github.com")
        XCTAssertEqual(Categorizer.domain(fromURL: "https://user:pass@docs.google.com/document/d/XYZ/edit", privateWindow: false), "docs.google.com")
        XCTAssertEqual(Categorizer.domain(fromURL: "http://localhost:3000/admin", privateWindow: false), "localhost")
        XCTAssertEqual(Categorizer.domain(fromURL: "HTTPS://Cs.Illinois.EDU/courses/cs341", privateWindow: false), "cs.illinois.edu")
    }

    func testPrivateWindowsAndNonWebPagesYieldNothing() {
        XCTAssertNil(Categorizer.domain(fromURL: "https://github.com/x", privateWindow: true))
        for u in ["file:///Users/me/secret.pdf", "about:blank", "chrome://settings", "data:text/html,hi", "javascript:alert(1)", "", "not a url"] {
            XCTAssertNil(Categorizer.domain(fromURL: u, privateWindow: false), u)
        }
    }

    func testDomainLists() {
        let s = ActivitySettings()
        XCTAssertEqual(Categorizer.listedCategory("gist.github.com", s), .focus)
        XCTAssertEqual(Categorizer.listedCategory("courses.illinois.edu", s), .focus)
        XCTAssertEqual(Categorizer.listedCategory("m.youtube.com", s), .leisure)
        XCTAssertNil(Categorizer.listedCategory("notgithub.com", s))
        XCTAssertNil(Categorizer.listedCategory("example.com", s))
    }

    func testSamplesAndPersistedContextNeverContainURLsOrTitles() async throws {
        let url = "https://github.com/org/secret-repo/pull/42?token=abc"
        let title = "Fix auth bypass · Pull Request #42 · secret-repo"
        // The sample only ever receives the reduced domain.
        let sample = ActivitySample(time: Date(), frontmostBundleID: "com.google.Chrome", appCategory: .neutral,
                                    tabDomain: Categorizer.domain(fromURL: url, privateWindow: false), tabCategory: .focus)
        let json = String(decoding: try JSONEncoder().encode(sample), as: UTF8.self)
        XCTAssertFalse(json.contains("secret-repo"))
        XCTAssertFalse(json.contains("token"))
        XCTAssertFalse(json.contains("Pull Request"))
        // No field exists to hold them.
        let fields = Mirror(reflecting: sample).children.compactMap(\.label)
        XCTAssertFalse(fields.contains { $0.lowercased().contains("url") || $0.lowercased().contains("title") })

        // Run a full decision and look at everything written to disk.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("atha-privacy-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try Store(path: dir.appendingPathComponent("db.sqlite").path)
        var ctx = ContextSnapshot(frontmostApp: "Google Chrome")
        ctx.tabDomain = sample.tabDomain; ctx.tabCategory = sample.tabCategory; ctx.focusState = .deepFocus; ctx.focusScore = 0.8
        let n = NotificationItem(sourceApp: "Mail", app: "Mail", title: "Hi", body: "Lunch?")
        let d = await DecisionPipeline(settings: AppSettings(), provider: MockProvider(json: #"{"action":"hold","importance":2,"reason":"x"}"#))
            .decide(n, context: ctx)
        try store.record(n, decision: d, context: ctx)
        try store.setDomainLabel("github.com", .focus)
        let log = AthaLog(directory: dir)
        log.decision(n, d, context: ctx, dismissed: nil)
        log.debug("probe")
        try await Task.sleep(nanoseconds: 200_000_000)

        // Private window: nothing at all about the tab.
        let priv = ActivitySample(time: Date(), frontmostBundleID: "com.google.Chrome", tabDomain: Categorizer.domain(fromURL: url, privateWindow: true), privateWindow: true)
        XCTAssertNil(priv.tabDomain)

        for file in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            let data = try Data(contentsOf: dir.appendingPathComponent(file))
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertFalse(text.contains("secret-repo"), file)
            XCTAssertFalse(text.contains("token=abc"), file)
            XCTAssertFalse(text.contains("Fix auth bypass"), file)
            XCTAssertFalse(text.contains("Lunch?") && file.hasSuffix(".log"), "logs never hold notification text: \(file)")
            XCTAssertFalse(text.contains("Lunch?") && file.hasSuffix(".jsonl"), "logs never hold notification text: \(file)")
        }
        _ = title
    }

    func testDomainLabelParsing() {
        XCTAssertEqual(DomainLabeler.parse(#"{"label":"leisure"}"#), .leisure)
        XCTAssertEqual(DomainLabeler.parse("```json\n{\"label\": \"Focus\"}\n```"), .focus)
        XCTAssertNil(DomainLabeler.parse(#"{"label":"communicating"}"#))
        XCTAssertNil(DomainLabeler.parse("leisure"))
    }
}
