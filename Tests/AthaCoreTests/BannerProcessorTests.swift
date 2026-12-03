import XCTest
@testable import AthaCore

@MainActor
final class BannerProcessorTests: XCTestCase {
    let holdJSON = #"{"action":"hold","importance":1,"reason":"Promotion."}"#

    func banner(_ id: String, app: String = "Shopping", body: String = "Flash sale ends tonight") -> BannerCandidate {
        BannerCandidate(bannerID: id, subrole: "AXNotificationCenterBanner", desc: "\(app), \(body)",
                        labeled: ["body": body], unlabeled: [], closeAction: "Name:Close")
    }

    func makeProcessor(mode: OperatingMode, provider: ClassifierProvider, store: Store?, dismissCalls: @escaping () -> Void) -> BannerProcessor {
        var s = AppSettings(); s.mode = mode
        return BannerProcessor(store: store, log: nil, settings: { s }, provider: { provider },
                               context: { ContextSnapshot(frontmostApp: "Xcode") },
                               dismiss: { _ in dismissCalls(); return true })
    }

    func testShadowModeDecidesAndRecordsButNeverDismisses() async throws {
        let store = try Store(path: ":memory:")
        var dismissals = 0
        let p = makeProcessor(mode: .shadow, provider: MockProvider(json: holdJSON), store: store) { dismissals += 1 }
        let result = await p.process(banner("a"))
        let out = try XCTUnwrap(result)
        XCTAssertEqual(out.decision.action, .hold)
        XCTAssertEqual(out.mode, .shadow)
        XCTAssertNil(out.dismissed)
        XCTAssertEqual(dismissals, 0)
        let row = try XCTUnwrap(store.recent().first)
        XCTAssertEqual(row.status, .wouldHold)
        XCTAssertEqual(row.mode, .shadow)
        XCTAssertEqual(try store.heldCount(), 0, "shadow holds never reach the digest")
        XCTAssertEqual(try store.decisions(.holds).count, 1, "but they are reviewable")
    }

    func testActiveModeDismissesHolds() async throws {
        let store = try Store(path: ":memory:")
        var dismissals = 0
        let p = makeProcessor(mode: .active, provider: MockProvider(json: holdJSON), store: store) { dismissals += 1 }
        let result = await p.process(banner("a"))
        let out = try XCTUnwrap(result)
        XCTAssertEqual(out.dismissed, true)
        XCTAssertEqual(dismissals, 1)
        XCTAssertEqual(try store.heldCount(), 1)
        XCTAssertNotNil(try store.recent().first?.totalMs)
    }

    func testActiveModeNeverDismissesShows() async throws {
        var dismissals = 0
        let p = makeProcessor(mode: .active, provider: MockProvider(json: #"{"action":"show","importance":9,"reason":"DM"}"#),
                              store: nil) { dismissals += 1 }
        _ = await p.process(banner("a"))
        XCTAssertEqual(dismissals, 0)
    }

    func testPausedShowsWithoutClassifier() async throws {
        let mock = MockProvider(json: holdJSON)
        var dismissals = 0
        let p = makeProcessor(mode: .paused, provider: mock, store: nil) { dismissals += 1 }
        let result = await p.process(banner("a"))
        let out = try XCTUnwrap(result)
        XCTAssertEqual(out.decision.source, .paused)
        XCTAssertEqual(mock.calls, 0)
        XCTAssertEqual(dismissals, 0)
    }

    func testUnrecognizedAndOwnBannersAreLeftAlone() async {
        var dismissals = 0
        let p = makeProcessor(mode: .active, provider: MockProvider(json: holdJSON), store: nil) { dismissals += 1 }
        let empty = BannerCandidate(bannerID: "x", subrole: "AXNotificationCenterBanner", desc: "", labeled: [:],
                                    unlabeled: [], closeAction: "Name:Close")
        let none = await p.process(empty)
        XCTAssertNil(none)
        XCTAssertEqual(p.unrecognizedCount, 1)
        let own = await p.process(banner("y", app: "Atha", body: "Released"))
        XCTAssertNil(own)
        XCTAssertEqual(dismissals, 0)
    }

    func testReviewFilters() async throws {
        let store = try Store(path: ":memory:")
        let p = makeProcessor(mode: .shadow, provider: MockProvider(json: holdJSON), store: store) {}
        for i in 0..<3 { _ = await p.process(banner("b\(i)")) }
        let rows = try store.decisions(.all)
        try store.setFeedback(decisionID: rows[0].id, rating: -1)
        try store.setFeedback(decisionID: rows[1].id, rating: 1)
        XCTAssertEqual(try store.decisions(.unreviewed).count, 1)
        XCTAssertEqual(try store.decisions(.wrong).count, 1)
        XCTAssertEqual(try store.decisions(.shows).count, 0)
    }

    func testFirstLaunchDefaultsToShadowAndLegacyPausedMigrates() throws {
        XCTAssertEqual(AppSettings().mode, .shadow)
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"paused":true}"#.utf8))
        XCTAssertEqual(legacy.mode, .paused)
        let empty = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty.mode, .shadow)
        let tooLong = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"classifierTimeout":5}"#.utf8))
        XCTAssertEqual(tooLong.classifierTimeout, 2.0)
    }
}
