import XCTest
@testable import AthaCore

/// Real network calls. Skipped unless ATHA_LIVE_TESTS=1 (needs Ollama running and/or ANTHROPIC_API_KEY).
final class LiveProviderTests: XCTestCase {
    func liveOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ATHA_LIVE_TESTS"] == "1", "set ATHA_LIVE_TESTS=1")
    }
    let promo = NotificationItem(sourceApp: "Shopping", app: "Shopping", title: "", body: "Flash sale! 30% off sneakers ends tonight")

    func testAnthropicProviderEndToEnd() async throws {
        try liveOnly()
        let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        try XCTSkipIf(key == nil, "no ANTHROPIC_API_KEY")
        var s = AppSettings(); s.provider = .anthropic; s.classifierTimeout = 2.0
        let p = AnthropicProvider(model: s.anthropicModel, apiKey: { key })
        // Generous deadline for the network here; the app enforces 2s.
        var lenient = s; lenient.classifierTimeout = 10
        let d = await DecisionPipeline(settings: lenient, provider: p).decide(promo, context: ContextSnapshot(frontmostApp: "Xcode"))
        print("anthropic:", d.action, d.importance as Any, d.latencyMs, "ms", d.reason)
        XCTAssertEqual(d.source, .classifier, d.reason)
    }

    func testOllamaProviderEndToEnd() async throws {
        try liveOnly()
        let s = AppSettings()
        let p = OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        let d = await DecisionPipeline(settings: s, provider: p).decide(promo, context: ContextSnapshot(frontmostApp: "Xcode"))
        print("ollama:", d.action, d.importance as Any, d.latencyMs, "ms", d.reason)
        XCTAssertEqual(d.source, .classifier, d.reason)
    }
}

/// Prints how the local model rates a spread of notifications under the importance rubric.
final class LiveCalibrationTests: XCTestCase {
    func testLocalModelCalibration() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ATHA_LIVE_TESTS"] == "1", "set ATHA_LIVE_TESTS=1")
        let s = AppSettings()
        let p = OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        var ctx = ContextSnapshot(frontmostApp: "Visual Studio Code"); ctx.appCategory = .focus; ctx.focusState = .deepFocus; ctx.focusScore = 0.8
        let cases: [(String, String, String, ClosedRange<Int>)] = [
            ("Shopping", "", "Flash sale! 30% off sneakers ends tonight", 0...3),
            ("Instagram", "", "jordan.k and 12 others liked your photo", 0...3),
            ("Mail", "Medium Daily Digest", "Top stories for you this week", 0...4),
            ("Slack", "Priya", "Can you review my PR before 3pm? Blocking the release", 6...10),
            ("GitHub", "CI", "Build failed on main: 3 tests failing in AuthTests", 5...10),
            ("Messages", "Mom", "Call me when you can, no rush", 3...7),
        ]
        var misses = 0
        for (app, title, body, expected) in cases {
            let n = NotificationItem(sourceApp: app, app: app, title: title, body: body)
            let d = await DecisionPipeline(settings: s, provider: p).decide(n, context: ctx)
            let ok = d.importance.map(expected.contains) ?? false
            if !ok { misses += 1 }
            print("calibration: \(ok ? "ok  " : "MISS") \(app): importance=\(d.importance.map(String.init) ?? "-") related=\(d.related) expected=\(expected) \(d.latencyMs)ms")
        }
        print("calibration: \(misses) of \(cases.count) outside the expected range")
    }
}

final class LiveMeetingInflationTests: XCTestCase {
    /// Casual chat during a meeting must not be rated as urgent (it used to come back as exactly 9).
    func testCasualChatDuringAMeetingStaysBelowTheMeetingBar() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ATHA_LIVE_TESTS"] == "1", "set ATHA_LIVE_TESTS=1")
        let s = AppSettings()
        let p = OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        var ctx = ContextSnapshot(frontmostApp: "zoom.us", meetingApp: "Zoom"); ctx.focusState = .meetingOrPresenting; ctx.focusScore = 1
        let casual = [("Messages", "Jordan", "are you coming tonight?"), ("Messages", "Sam", "lol did you see this"),
                      ("Messages", "Mom", "Dinner at 7?"), ("Discord", "#general", "anyone up for games later?")]
        var held = 0
        for (app, who, body) in casual {
            let d = await DecisionPipeline(settings: s, provider: p).decide(NotificationItem(sourceApp: app, app: app, title: who, body: body), context: ctx)
            print("meeting: \(app)/\(who) importance=\(d.importance.map(String.init) ?? "-") -> \(d.action)")
            if d.action == .hold { held += 1 }
        }
        let urgent = await DecisionPipeline(settings: s, provider: p).decide(
            NotificationItem(sourceApp: "Messages", app: "Messages", title: "Riley", body: "I'm locked out of the apartment, can you call me ASAP?"), context: ctx)
        print("meeting: urgent importance=\(urgent.importance.map(String.init) ?? "-") -> \(urgent.action)")
        XCTAssertEqual(held, casual.count, "casual chat is held in a meeting")
        XCTAssertEqual(urgent.action, .show, "a real emergency still gets through")
    }
}

final class LiveDigestTests: XCTestCase {
    func testLocalDigestSummary() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ATHA_LIVE_TESTS"] == "1", "set ATHA_LIVE_TESTS=1")
        let s = AppSettings()
        let p = OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        func d(_ app: String, _ title: String, _ body: String, _ imp: Int) -> StoredDecision {
            StoredDecision(id: 1, notification: NotificationItem(sourceApp: app, app: app, title: title, body: body), status: .held,
                           decision: Decision(action: .hold, importance: imp, reason: "", source: .classifier), decidedAt: Date(),
                           context: nil, feedback: nil, mode: .active, dismissed: true, totalMs: 1)
        }
        let items = [d("Slack", "Priya", "Can you approve the Q3 budget by 4pm?", 7),
                     d("Shopping", "", "Flash sale! 40% off sneakers", 1),
                     d("GitHub", "CI", "Build passed on feature/login", 4),
                     d("Mail", "Landlord", "Please confirm a time for the plumber tomorrow", 6),
                     d("Instagram", "", "jordan liked your photo", 1)]
        let start = Date()
        let sum = await DigestSummarizer.summarize(items, provider: p)
        print("digest: fromModel=\(sum.fromModel) \(Int(Date().timeIntervalSince(start) * 1000))ms headline=\(sum.headline)")
        func names(_ ids: [UUID]) -> [String] { ids.compactMap { id in items.first { $0.notification.id == id }?.notification.app } }
        print("digest: decide=\(names(sum.needsDecision)) info=\(names(sum.informational)) ignore=\(names(sum.ignore))")
        XCTAssertTrue(sum.fromModel)
    }
}

final class LiveFewShotTests: XCTestCase {
    func testExamplesShiftTheLocalModel() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ATHA_LIVE_TESTS"] == "1", "set ATHA_LIVE_TESTS=1")
        let s = AppSettings()
        let p = OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        var ctx = ContextSnapshot(frontmostApp: "Xcode"); ctx.focusState = .deepFocus; ctx.focusScore = 0.8
        let n = NotificationItem(sourceApp: "Mail", app: "Mail", title: "Stratechery", subtitle: "Daily Update", body: "Apple's AI strategy and the App Store")
        func ex(_ body: String, mark: Int) -> StoredDecision {
            StoredDecision(id: Int64.random(in: 1...999), notification: NotificationItem(sourceApp: "Mail", app: "Mail", title: "Stratechery", subtitle: "Daily Update", body: body),
                           status: .wouldHold, decision: Decision(action: .hold, importance: 3, reason: "newsletter", source: .classifier,
                                                                  focusState: .deepFocus, focusScore: 0.8, threshold: 8, thresholdBand: .high),
                           decidedAt: Date(), context: nil, feedback: mark, mode: .shadow, dismissed: nil, totalMs: 1)
        }
        let shots = [ex("The Nvidia earnings call", mark: -1), ex("Microsoft and OpenAI", mark: -1)]
        var plain: [Int] = [], withShots: [Int] = [], ms: [Int] = []
        for _ in 0..<3 {
            plain.append(await DecisionPipeline(settings: s, provider: p).decide(n, context: ctx).importance ?? -1)
            let d = await DecisionPipeline(settings: s, provider: p).decide(n, context: ctx, examples: shots)
            withShots.append(d.importance ?? -1); ms.append(d.latencyMs)
        }
        print("fewshot: without examples \(plain), with 2 'wrong hold' examples \(withShots), latency \(ms) ms")
    }
}
