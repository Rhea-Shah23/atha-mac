import XCTest
@testable import AthaCore

final class FixtureRedactorTests: XCTestCase {
    func text(_ id: String?, _ v: String) -> AXNode { AXNode(role: "AXStaticText", identifier: id, value: v) }
    let close = ["AXPress", "Name:Close\nTarget:0x0\nSelector:(null)"]

    func testRedactsContentButKeepsParsing() throws {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterAlertStack",
                            identifier: "calendar.event.3281::someone@example.com::0d4b::1440",
                            desc: "Notion Calendar, Founders General Meeting, 3 – 4:30 PM, stacked, from iPhone", actions: close,
                            children: [text("header", "TIME SENSITIVE"), text("title", "Founders General Meeting"),
                                       text("body", "3 – 4:30 PM"), text(nil, "10m ago"), AXNode(role: "AXImage", desc: "Priya Shah")])
        let f = FixtureRedactor.capture(banner, origin: "test")
        let json = String(decoding: try JSONEncoder().encode(f), as: UTF8.self)
        for secret in ["Founders", "General Meeting", "4:30", "someone@example.com", "3281", "Priya"] {
            XCTAssertFalse(json.contains(secret), secret)
        }
        XCTAssertTrue(json.contains("TIME SENSITIVE"))
        XCTAssertTrue(json.contains("10m ago"))
        XCTAssertEqual(f.node.desc, "Notion Calendar, title-1, body-1, stacked, from iPhone")
        XCTAssertEqual(f.expect, .init(parses: true, app: "Notion Calendar", hasTitle: true, hasSubtitle: false, hasBody: true,
                                       timeSensitive: true, hasCloseAction: true))
        // The redacted copy parses the same way as the original.
        let item = try XCTUnwrap(NotificationParser.parse(BannerScanner.candidate(from: FixtureRedactor.node(f.node))))
        XCTAssertEqual(item.sourceApp, "Notion Calendar")
        XCTAssertTrue(item.timeSensitive)
        XCTAssertEqual(item.title, "title-1")
    }

    func testAppNameWithCommaAndRepeatedText() throws {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", identifier: "ABC",
                            desc: "Acme, Inc., Dana, Dana sent 2 photos", actions: close,
                            children: [text("title", "Dana"), text("body", "Dana sent 2 photos")])
        let f = FixtureRedactor.capture(banner, origin: "test")
        XCTAssertEqual(f.node.desc, "Acme, Inc., title-1, body-1")
        XCTAssertEqual(f.expect.app, "Acme, Inc.")
        let item = try XCTUnwrap(NotificationParser.parse(BannerScanner.candidate(from: FixtureRedactor.node(f.node))))
        XCTAssertEqual(item.sourceApp, "Acme, Inc.")
    }

    func testInvisibleMarksInAppNames() throws {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", identifier: "W",
                            desc: "\u{200E}WhatsApp, Mom, hello", actions: close,
                            children: [text("title", "Mom"), text("body", "hello")])
        let f = FixtureRedactor.capture(banner, origin: "test")
        XCTAssertEqual(f.expect.app, "WhatsApp")
        XCTAssertEqual(f.node.desc, "\u{200E}WhatsApp, title-1, body-1")
        let item = try XCTUnwrap(NotificationParser.parse(BannerScanner.candidate(from: FixtureRedactor.node(f.node))))
        XCTAssertEqual(item.app, "WhatsApp")
    }

    func testStacksFallBackToClearAll() {
        let stack = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBannerStack", identifier: "S", desc: "Discord, a, b",
                           actions: ["AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", "Name:Clear All\nTarget:0x0\nSelector:(null)"],
                           children: [text("title", "a"), text("body", "b")])
        XCTAssertEqual(BannerScanner.candidate(from: stack).closeAction?.hasPrefix("Name:Clear All"), true)
        var single = stack; single.subrole = "AXNotificationCenterBanner"
        XCTAssertNil(BannerScanner.candidate(from: single).closeAction, "Clear All is only used for stacks")
    }

    func testUnparseableDescriptionIsFullyScrubbed() {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", identifier: "X",
                            desc: "Secret thing, with commas", children: [AXNode(role: "AXImage")])
        let f = FixtureRedactor.capture(banner, origin: "test")
        XCTAssertFalse(f.expect.parses)
        XCTAssertFalse(f.node.desc!.contains("Secret"))
    }
}
