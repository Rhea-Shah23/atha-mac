import XCTest
@testable import AthaCore

/// Fixtures mirror the AX trees captured by the Step 0 spike on macOS 26.6.2.
final class BannerParsingTests: XCTestCase {
    let closeActions = ["AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", "Name:Show\nTarget:0x0\nSelector:(null)",
                        "Name:Close\nTarget:0x0\nSelector:(null)"]

    func text(_ id: String?, _ v: String) -> AXNode { AXNode(role: "AXStaticText", identifier: id, value: v) }

    func liveBannerWindow(_ banner: AXNode) -> AXNode {
        AXNode(role: "AXWindow", subrole: "AXSystemDialog", title: "Notification Center", children: [
            AXNode(role: "AXGroup", subrole: "AXHostingView", children: [
                AXNode(role: "AXGroup", children: [
                    AXNode(role: "AXScrollArea", children: [banner]),
                    AXNode(role: "AXGroup", identifier: "widgets-overlay-view"),
                ]),
            ]),
        ])
    }

    var widgetWindow: AXNode {
        AXNode(role: "AXWindow", subrole: "AXUnknown", title: "Month and upcoming events", children: [
            AXNode(role: "AXGroup", subrole: "AXHostingView", children: [
                AXNode(role: "AXGroup", identifier: "widget-123:com.cron.calendar", desc: "Notion Calendar",
                       children: [text(nil, "December"), text(nil, "Week 49")]),
            ]),
        ])
    }

    var slackBanner: AXNode {
        AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", identifier: "72C44414-580C-4581-8AEA-3DCD66B8D167",
               desc: "Script Editor, Slack, Priya, Quarterly numbers are due today", actions: closeActions,
               children: [text("title", "Slack"), text("subtitle", "Priya"), text("body", "Quarterly numbers are due today")])
    }

    func testFindsLiveBannerAndIgnoresWidgets() throws {
        guard case .banners(let found) = BannerScanner.scan(windows: [liveBannerWindow(slackBanner), widgetWindow]) else {
            return XCTFail("expected live banners")
        }
        XCTAssertEqual(found.count, 1)
        let c = found[0]
        XCTAssertEqual(c.bannerID, "72C44414-580C-4581-8AEA-3DCD66B8D167")
        XCTAssertEqual(c.closeAction, "Name:Close\nTarget:0x0\nSelector:(null)")
        XCTAssertEqual(c.labeled, ["title": "Slack", "subtitle": "Priya", "body": "Quarterly numbers are due today"])
    }

    func testWidgetsOnlyMeansNothing() {
        guard case .banners(let found) = BannerScanner.scan(windows: [widgetWindow]) else { return XCTFail() }
        XCTAssertTrue(found.isEmpty)
    }

    func testSimulatedBannerMapsTitleToApp() throws {
        guard case .banners(let found) = BannerScanner.scan(windows: [liveBannerWindow(slackBanner)]) else { return XCTFail() }
        let plain = try XCTUnwrap(NotificationParser.parse(found[0]))
        XCTAssertEqual(plain.app, "Script Editor", "no remapping outside developer mode")
        XCTAssertEqual(plain.title, "Slack")
        let n = try XCTUnwrap(NotificationParser.parse(found[0], remapSimulated: true))
        XCTAssertEqual(n.sourceApp, "Script Editor")
        XCTAssertEqual(n.app, "Slack")
        XCTAssertEqual(n.title, "Priya")
        XCTAssertEqual(n.subtitle, "")
        XCTAssertEqual(n.body, "Quarterly numbers are due today")
    }

    func testRealAppBannerWithCommaInAppNameAndIPhoneSuffix() throws {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", identifier: "1C8D",
                            desc: "Acme, Inc., Build failed, main is red, from iPhone", actions: closeActions,
                            children: [text("title", "Build failed"), text("body", "main is red"), text(nil, "10m ago")])
        let c = BannerScanner.candidate(from: banner)
        let n = try XCTUnwrap(NotificationParser.parse(c))
        XCTAssertEqual(n.sourceApp, "Acme, Inc.")
        XCTAssertEqual(n.app, "Acme, Inc.")
        XCTAssertEqual(n.title, "Build failed")
        XCTAssertEqual(n.body, "main is red")
        XCTAssertTrue(n.fromIPhone)
    }

    func testTimeSensitiveAlertStack() throws {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterAlertStack", identifier: "calendar.event.1",
                            desc: "Notion Calendar, Founders General Meeting, 3 – 4:30 PM, stacked", actions: closeActions,
                            children: [text("header", "TIME SENSITIVE"), text("title", "Founders General Meeting"), text("body", "3 – 4:30 PM")])
        let n = try XCTUnwrap(NotificationParser.parse(BannerScanner.candidate(from: banner)))
        XCTAssertEqual(n.app, "Notion Calendar")
        XCTAssertTrue(n.timeSensitive)
        XCTAssertEqual(n.title, "Founders General Meeting")
    }

    func testUnlabeledTextsFallback() throws {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", desc: "Mail, Team, Lunch?",
                            children: [text(nil, "Team"), text(nil, "now"), text(nil, "Lunch?")])
        let c = BannerScanner.candidate(from: banner)
        XCTAssertEqual(c.bannerID, "desc:Mail, Team, Lunch?", "falls back to the description when there is no AX identifier")
        let n = try XCTUnwrap(NotificationParser.parse(c))
        XCTAssertEqual(n.app, "Mail"); XCTAssertEqual(n.title, "Team"); XCTAssertEqual(n.body, "Lunch?")
    }

    func testUnrecognizedFormatReturnsNil() {
        let banner = AXNode(role: "AXGroup", subrole: "AXNotificationCenterBanner", identifier: "X", desc: "Something",
                            children: [AXNode(role: "AXImage")])
        XCTAssertNil(NotificationParser.parse(BannerScanner.candidate(from: banner)))
        XCTAssertNil(BannerScanner.candidate(from: banner).closeAction)
    }

    func testOpenPanelIsNeverTreatedAsBanners() {
        let panel = AXNode(role: "AXWindow", subrole: "AXSystemDialog", title: "Notification Center", children: [
            AXNode(role: "AXGroup", subrole: "AXHostingView", children: [AXNode(role: "AXGroup", children: [
                AXNode(role: "AXScrollArea", children: [
                    AXNode(role: "AXGroup", identifier: "AXNotificationListItems", children: [
                        slackBanner,
                        AXNode(role: "AXGroup", subrole: "AXNotificationCenterBannerStack", identifier: "019C", desc: "Script Editor, Mail, x, stacked",
                               children: [text("title", "Mail"), text("body", "x")]),
                        AXNode(role: "AXButton", identifier: "AXShowHistoryButton", desc: "75 more notifications"),
                    ]),
                    AXNode(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderGrid"),
                ]),
            ])]),
        ])
        guard case .panelOpen(let ids) = BannerScanner.scan(windows: [panel, widgetWindow]) else { return XCTFail("panel not detected") }
        XCTAssertEqual(Set(ids), ["72C44414-580C-4581-8AEA-3DCD66B8D167", "019C"])
    }
}
