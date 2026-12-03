import XCTest
@testable import AthaCore

final class ProtectionRulesTests: XCTestCase {
    let s = ProtectionSettings()
    func n(_ app: String, _ title: String = "", _ body: String, ts: Bool = false) -> NotificationItem {
        NotificationItem(sourceApp: app, app: app, title: title, body: body, timeSensitive: ts)
    }
    func reason(_ x: NotificationItem) -> String? { ProtectionRules.protectedReason(x, s) }

    func testSecurityCodes() {
        for x in [n("Messages", "Bank", "Your verification code is 482913"),
                  n("Script Editor", "Bank", "Your verification code is 482913. Do not share it."),
                  n("Messages", "", "Your Venmo code is 1234, don't share it"),
                  n("Messages", "", "G-582910 is your Google verification code."),
                  n("Messages", "", "Use 123 456 to sign in to Slack"),
                  n("Mail", "Apple", "Your Apple Account code is: 7731"),
                  n("1Password", "", "One-time password: 9182-7731"),
                  n("Mail", "Google", "Security alert: new sign-in on Mac"),
                  n("Mail", "GitHub", "Your password was changed")] {
            XCTAssertEqual(reason(x), "Protected: " + (x.body.contains("alert") || x.body.contains("password was") ? "security alert" : "security or verification code"), x.body)
        }
    }

    func testNotSecurityCodes() {
        for x in [n("Slack", "Priya", "Quarterly numbers are due today"),
                  n("Mail", "Shop", "Use code SAVE20 for 20% off"),
                  n("Slack", "Dana", "The 2024 roadmap is ready"),
                  n("Messages", "Mom", "Call me at 3:30"),
                  n("Mail", "Order", "Your order #48213 shipped"),
                  n("GitHub", "CI", "Build 4821 passed in 3m"),
                  n("Mail", "Store", "Sign in to see prices from $1299.99"),
                  n("Mail", "Bank", "Your login streak: 1,234 days"),
                  n("Slack", "Dana", "Verify the 2.5123 build at 10:30")] {
            XCTAssertNil(reason(x), x.body)
        }
    }

    func testCalls() {
        XCTAssertEqual(reason(n("FaceTime", "Dana Lee", "FaceTime Video")), "Protected: phone or FaceTime call")
        XCTAssertEqual(reason(n("WhatsApp", "Dana", "Incoming voice call")), "Protected: phone or FaceTime call")
        XCTAssertNil(reason(n("FaceTime", "Dana Lee", "Missed FaceTime Video")), "missed calls can wait")
        var off = s; off.calls = false
        XCTAssertNil(ProtectionRules.protectedReason(n("FaceTime", "Dana Lee", "FaceTime Video"), off))
    }

    func testCalendarStartingSoon() {
        XCTAssertNotNil(reason(n("Calendar", "Design review", "3:00 – 4:00 PM")))
        XCTAssertNotNil(reason(n("Calendar", "Standup", "Now")))
        XCTAssertNotNil(reason(n("Notion Calendar", "1:1", "in 5 min")))
        XCTAssertNotNil(reason(n("Fantastical", "Lunch", "Starts at 12:30")))
        XCTAssertNotNil(reason(n("Notion Calendar", "Founders meeting", "", ts: true)))
        XCTAssertNil(reason(n("Calendar", "New Invitation", "Dana invited you to Planning, Tuesday 3:00 PM")))
        XCTAssertNil(reason(n("Calendar", "Planning", "Dana accepted your invitation")))
        XCTAssertNil(reason(n("Calendar", "Offsite", "Tomorrow at 9:00 AM")))
        XCTAssertNil(reason(n("Slack", "Dana", "meeting now?")), "only calendar apps")
        var custom = s; custom.calendarApps = ["MyCal"]
        XCTAssertNotNil(ProtectionRules.protectedReason(n("MyCal", "Sync", "Now"), custom))
    }

    func testProtectionBeatsPresentingFastPath() async {
        let pipeline = DecisionPipeline(settings: AppSettings(), provider: MockProvider(json: #"{"action":"hold","importance":1,"reason":"x"}"#))
        let d = await pipeline.decide(n("Messages", "", "Your verification code is 482913"),
                                      context: ContextSnapshot(presentingReason: "display mirroring is on"))
        XCTAssertEqual(d.action, .show)
        XCTAssertEqual(d.source, .rule)
    }
}

final class HealthTrackerTests: XCTestCase {
    func testAccessibilityRevokedIsTheOnlyIssueShown() {
        var h = HealthTracker()
        h.accessibilityGranted = false
        h.recordDismiss(success: false); h.recordDismiss(success: false)
        XCTAssertEqual(h.issues().map(\.kind), [.accessibility])
    }

    func testReadFailuresNeedGracePeriod() {
        var h = HealthTracker()
        let t0 = Date()
        h.recordRead(ok: false, at: t0)
        XCTAssertTrue(h.issues(now: t0.addingTimeInterval(5)).isEmpty)
        h.recordRead(ok: false, at: t0.addingTimeInterval(10)) // keeps the original start
        XCTAssertEqual(h.issues(now: t0.addingTimeInterval(16)).map(\.kind), [.notificationCenterUnreadable])
        h.recordRead(ok: true)
        XCTAssertTrue(h.issues(now: t0.addingTimeInterval(20)).isEmpty)
    }

    func testDismissFailuresAndRecovery() {
        var h = HealthTracker()
        h.recordDismiss(success: false)
        XCTAssertTrue(h.issues().isEmpty)
        h.recordDismiss(success: false)
        XCTAssertEqual(h.issues().map(\.kind), [.dismissFailing])
        h.recordDismiss(success: true)
        XCTAssertTrue(h.issues().isEmpty)
    }

    func testUnknownFormatsExpire() {
        var h = HealthTracker()
        let t0 = Date()
        h.recordUnrecognized(at: t0); h.recordUnrecognized(at: t0.addingTimeInterval(60))
        XCTAssertEqual(h.issues(now: t0.addingTimeInterval(61)).map(\.kind), [.unknownFormat])
        XCTAssertTrue(h.issues(now: t0.addingTimeInterval(3700)).isEmpty)
    }
}

@MainActor
final class FailOpenTests: XCTestCase {
    let holdJSON = #"{"action":"hold","importance":1,"reason":"Promotion."}"#
    func banner(close: String? = "Name:Close") -> BannerCandidate {
        BannerCandidate(bannerID: UUID().uuidString, subrole: "AXNotificationCenterBanner", desc: "Shop, Sale",
                        labeled: ["body": "Sale"], unlabeled: [], closeAction: close)
    }

    func testSlowContextHitsTheOverallDeadlineAndShows() async throws {
        var s = AppSettings(); s.mode = .active
        var dismissals = 0
        let p = BannerProcessor(store: nil, log: nil, settings: { s }, provider: { MockProvider(json: self.holdJSON) },
                                context: { try? await Task.sleep(nanoseconds: 3_000_000_000); return ContextSnapshot() },
                                dismiss: { _ in dismissals += 1; return true })
        p.deadline = 0.3
        let start = Date()
        let result = await p.process(banner())
        let out = try XCTUnwrap(result)
        XCTAssertEqual(out.decision.action, .show)
        XCTAssertEqual(out.decision.source, .fallback)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0)
        XCTAssertEqual(dismissals, 0)
    }

    func testMissingCloseActionReportsDismissFailure() async {
        var s = AppSettings(); s.mode = .active
        var results: [Bool] = []
        let p = BannerProcessor(store: nil, log: nil, settings: { s }, provider: { MockProvider(json: self.holdJSON) },
                                context: { ContextSnapshot() }, dismiss: { _ in XCTFail("must not be called"); return true })
        p.onDismissResult = { results.append($0) }
        _ = await p.process(banner(close: nil))
        XCTAssertEqual(results, [false])
    }

    func testTimedPause() {
        var s = AppSettings(); s.mode = .active
        let now = Date()
        s.pausedUntil = now.addingTimeInterval(3600)
        XCTAssertEqual(s.effectiveMode(now: now), .paused)
        XCTAssertEqual(s.effectiveMode(now: now.addingTimeInterval(3601)), .active, "expires on its own")
    }
}

final class AppRuleTests: XCTestCase {
    func n(_ app: String, _ body: String) -> NotificationItem { NotificationItem(sourceApp: app, app: app, title: "", body: body) }

    func testPerAppRulesAndOrdering() async {
        var s = AppSettings()
        s.appRules = ["linkedin": .alwaysHold, "Mail": .alwaysShow]
        let mock = MockProvider(json: #"{"action":"show","importance":9,"reason":"x"}"#)
        let p = DecisionPipeline(settings: s, provider: mock)
        let held = await p.decide(n("LinkedIn", "Jobs for you"), context: ContextSnapshot())
        XCTAssertEqual(held.action, .hold, "case-insensitive app match")
        let shown = await p.decide(n("Mail", "Newsletter"), context: ContextSnapshot(presentingReason: "mirroring"))
        XCTAssertEqual(shown.action, .show, "always show beats the presenting fast path")
        let code = await p.decide(n("LinkedIn", "Your verification code is 112233"), context: ContextSnapshot())
        XCTAssertEqual(code.action, .show, "protected categories beat always hold")
        var vip = s; vip.vipSenders = ["Dana"]
        let fromVIP = await DecisionPipeline(settings: vip, provider: mock).decide(n("LinkedIn", "Dana sent you a message"), context: ContextSnapshot())
        XCTAssertEqual(fromVIP.action, .show, "VIPs beat always hold")
        XCTAssertEqual(mock.calls, 0)
    }
}
