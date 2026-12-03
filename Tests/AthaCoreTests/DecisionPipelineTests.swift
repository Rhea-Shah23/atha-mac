import XCTest
@testable import AthaCore

/// Scripted classifier that records whether it was called.
final class MockProvider: ClassifierProvider, @unchecked Sendable {
    let name = "mock"
    let model = "mock-1"
    var reply: Result<String, Error>
    var delay: TimeInterval
    private(set) var calls = 0
    private(set) var lastUser: String?
    private(set) var lastImage: Data?

    init(_ reply: Result<String, Error>, delay: TimeInterval = 0) { self.reply = reply; self.delay = delay }
    convenience init(json: String) { self.init(.success(json)) }

    func complete(system: String, user: String, image: Data?, jsonSchema: [String: Any]?, timeout: TimeInterval) async throws -> String {
        calls += 1; lastUser = user; lastImage = image
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        return try reply.get()
    }
}

final class DecisionPipelineTests: XCTestCase {
    let holdJSON = #"{"action":"hold","importance":2,"reason":"Social media like."}"#
    let promo = NotificationItem(sourceApp: "Instagram", app: "Instagram", title: "", body: "jordan liked your photo")
    let urgent = NotificationItem(sourceApp: "PagerDuty", app: "PagerDuty", title: "On-call", body: "URGENT: checkout API down")
    let fromDana = NotificationItem(sourceApp: "Slack", app: "Slack", title: "Dana Lee", body: "got a sec?")
    let normal = ContextSnapshot(frontmostApp: "Xcode")
    let presenting = ContextSnapshot(frontmostApp: "Keynote", presentingReason: "Keynote is playing")
    let sharing = ContextSnapshot(frontmostApp: "zoom.us", screenSharingReason: "Zoom window \"share toolbar\"")
    let meeting = ContextSnapshot(frontmostApp: "zoom.us", meetingApp: "Zoom")

    func settings(_ f: (inout AppSettings) -> Void = { _ in }) -> AppSettings {
        var s = AppSettings(); s.vipSenders = ["Dana Lee"]; s.keywords = ["urgent", "on-call"]; f(&s); return s
    }

    func testClassifierHoldIsUsed() async {
        let mock = MockProvider(json: holdJSON)
        let d = await DecisionPipeline(settings: settings(), provider: mock).decide(promo, context: normal)
        XCTAssertEqual(d.action, .hold)
        XCTAssertEqual(d.source, .classifier)
        XCTAssertEqual(d.importance, 2)
        XCTAssertTrue(d.reason.hasPrefix("Social media like."))
        XCTAssertEqual(mock.calls, 1)
        XCTAssertTrue(mock.lastUser!.contains("jordan liked your photo"))
        XCTAssertTrue(mock.lastUser!.contains("Frontmost app: Xcode"))
    }

    // Rule ordering

    func testPausedBeatsEverything() async {
        let mock = MockProvider(json: holdJSON)
        let d = await DecisionPipeline(settings: settings { $0.mode = .paused }, provider: mock).decide(promo, context: presenting)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .paused); XCTAssertEqual(mock.calls, 0)
    }

    func testKeywordBeatsPresentingFastPath() async {
        let mock = MockProvider(json: holdJSON)
        let d = await DecisionPipeline(settings: settings(), provider: mock).decide(urgent, context: presenting)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .rule); XCTAssertEqual(mock.calls, 0)
        XCTAssertEqual(d.reason, "Keyword match: urgent")
    }

    func testVIPBeatsClassifierHold() async {
        let mock = MockProvider(json: holdJSON)
        let d = await DecisionPipeline(settings: settings(), provider: mock).decide(fromDana, context: normal)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .rule); XCTAssertEqual(d.reason, "VIP match: Dana Lee")
        XCTAssertEqual(mock.calls, 0)
    }

    func testPresentingHoldsWithoutLLM() async {
        let mock = MockProvider(json: #"{"action":"show","importance":9,"reason":"x"}"#)
        for ctx in [presenting, sharing] {
            let d = await DecisionPipeline(settings: settings(), provider: mock).decide(promo, context: ctx)
            XCTAssertEqual(d.action, .hold, "\(ctx)"); XCTAssertEqual(d.source, .fastPath)
        }
        XCTAssertEqual(mock.calls, 0)
    }

    func testMeetingsGoToTheClassifierWithTheStrictestThreshold() async {
        let mock = MockProvider(json: #"{"action":"show","importance":8,"reason":"x"}"#)
        var ctx = meeting; ctx.focusState = .meetingOrPresenting; ctx.focusScore = 1
        let d = await DecisionPipeline(settings: settings(), provider: mock).decide(promo, context: ctx)
        XCTAssertEqual(d.source, .classifier); XCTAssertEqual(mock.calls, 1)
        XCTAssertEqual(d.threshold, 9)
        XCTAssertEqual(d.action, .hold, "8 < 9")
        XCTAssertTrue(mock.lastUser!.contains("In a meeting (Zoom)"))
    }

    // SHOW on any failure

    func testInvalidJSONFallsBackToShow() async {
        let d = await DecisionPipeline(settings: settings(), provider: MockProvider(json: "I think you should hold it")).decide(promo, context: normal)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .fallback)
        XCTAssertTrue(d.reason.contains("rejected"))
    }

    func testProviderErrorFallsBackToShow() async {
        let mock = MockProvider(.failure(ClassifierError.http(500, "boom")))
        let d = await DecisionPipeline(settings: settings(), provider: mock).decide(promo, context: normal)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .fallback)
    }

    func testTimeoutFallsBackToShow() async {
        let mock = MockProvider(.success(holdJSON), delay: 2)
        let start = Date()
        let d = await DecisionPipeline(settings: settings { $0.classifierTimeout = 0.2 }, provider: mock).decide(promo, context: normal)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .fallback)
        XCTAssertTrue(d.reason.contains("timed out"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0)
    }

    func testNoProviderShows() async {
        let d = await DecisionPipeline(settings: settings(), provider: nil).decide(promo, context: normal)
        XCTAssertEqual(d.action, .show); XCTAssertEqual(d.source, .fallback)
    }

    // Screenshot policy

    func testScreenshotOnlyAttachedWhenAllowed() async {
        let img = Data([0xFF, 0xD8])
        let mock = MockProvider(json: holdJSON)
        _ = await DecisionPipeline(settings: settings(), provider: mock).decide(promo, context: normal, screenshot: { img })
        XCTAssertNil(mock.lastImage, "screenshots are off by default")

        _ = await DecisionPipeline(settings: settings { $0.screenshotsEnabled = true; $0.provider = .anthropic }, provider: mock)
            .decide(promo, context: normal, screenshot: { img })
        XCTAssertNil(mock.lastImage, "never sent to a remote provider without the extra opt-in")

        _ = await DecisionPipeline(settings: settings { $0.screenshotsEnabled = true }, provider: mock)
            .decide(promo, context: normal, screenshot: { img })
        XCTAssertEqual(mock.lastImage, img)
        XCTAssertTrue(mock.lastUser!.contains("screenshot"))
    }

    func testSummaryFallsBackToCount() async {
        let p = DecisionPipeline(settings: settings(), provider: MockProvider(.failure(ClassifierError.http(500, ""))))
        let s = await p.summarize(app: "Mail", items: [promo, promo])
        XCTAssertEqual(s, "2 notifications from Mail")
    }
}

final class RuleEngineTests: XCTestCase {
    func testWordBoundaries() {
        XCTAssertTrue(RuleEngine.matches("urgent", in: "URGENT: please look"))
        XCTAssertFalse(RuleEngine.matches("urgent", in: "the insurgent plot"))
        XCTAssertTrue(RuleEngine.matches("on-call", in: "You are on-call tonight"))
        XCTAssertTrue(RuleEngine.matches("Dana", in: "Message from dana."))
        XCTAssertFalse(RuleEngine.matches("Dana", in: "Danaher earnings"))
        XCTAssertTrue(RuleEngine.matches("@dana", in: "hey @dana!"))
    }

    func testVIPCheckedBeforeKeywordAndBlankEntriesIgnored() {
        let n = NotificationItem(sourceApp: "Slack", app: "Slack", title: "Dana", body: "urgent")
        XCTAssertEqual(RuleEngine(vipSenders: ["  ", "Dana"], keywords: ["urgent", ""]).alwaysShowReason(for: n), "VIP match: Dana")
        XCTAssertNil(RuleEngine(vipSenders: [""], keywords: [" "]).alwaysShowReason(for: n))
    }

    func testAppNameIsNotMatched() {
        let n = NotificationItem(sourceApp: "Urgent Care", app: "Urgent Care", title: "Hi", body: "reminder")
        XCTAssertNil(RuleEngine(vipSenders: [], keywords: ["urgent"]).alwaysShowReason(for: n))
    }
}
