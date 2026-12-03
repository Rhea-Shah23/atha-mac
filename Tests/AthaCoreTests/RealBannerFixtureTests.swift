import XCTest
@testable import AthaCore

/// Redacted snapshots of real notifications captured on macOS 26.6 (see Fixtures/ and FixtureCapture).
final class RealBannerFixtureTests: XCTestCase {
    func fixtures() throws -> [(name: String, fixture: BannerFixture)] {
        let urls = try XCTUnwrap(Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Fixtures"))
        XCTAssertGreaterThan(urls.count, 20)
        return try urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.map {
            ($0.lastPathComponent, try JSONDecoder().decode(BannerFixture.self, from: Data(contentsOf: $0)))
        }
    }

    func testEveryRealFixtureParsesLikeItsOriginal() throws {
        for (name, f) in try fixtures() {
            let c = BannerScanner.candidate(from: FixtureRedactor.node(f.node))
            let item = NotificationParser.parse(c)
            XCTAssertEqual(item != nil, f.expect.parses, name)
            guard let item else { continue }
            XCTAssertEqual(item.sourceApp, f.expect.app, name)
            XCTAssertEqual(!item.title.isEmpty, f.expect.hasTitle, name)
            XCTAssertEqual(!item.subtitle.isEmpty, f.expect.hasSubtitle, name)
            XCTAssertEqual(!item.body.isEmpty, f.expect.hasBody, name)
            XCTAssertEqual(item.timeSensitive, f.expect.timeSensitive, name)
            XCTAssertFalse(item.sourceApp.unicodeScalars.contains { NotificationParser.invisibles.contains($0) }, "invisible marks stripped: \(name)")
            XCTAssertFalse(item.body.hasSuffix(" ago"), "timestamps are not body text: \(name)")
        }
    }

    func testEveryRealFixtureCanBeDismissed() throws {
        for (name, f) in try fixtures() {
            let c = BannerScanner.candidate(from: FixtureRedactor.node(f.node))
            XCTAssertNotNil(c.closeAction, "no dismiss action for \(f.node.subrole ?? "?"): \(name)")
        }
    }

    func testRealFixturesAsLiveBannersAndInsideTheOpenPanel() throws {
        let nodes = try fixtures().map { FixtureRedactor.node($0.fixture.node) }
        for n in nodes {
            let live = AXNode(role: "AXWindow", subrole: "AXSystemDialog", title: "Notification Center", children: [
                AXNode(role: "AXGroup", children: [AXNode(role: "AXScrollArea", children: [n])])])
            guard case .banners(let found) = BannerScanner.scan(windows: [live]) else { return XCTFail("live banner taken for panel") }
            XCTAssertEqual(found.count, 1)
        }
        let panel = AXNode(role: "AXWindow", subrole: "AXSystemDialog", title: "Notification Center", children: [
            AXNode(role: "AXGroup", children: [AXNode(role: "AXScrollArea", children: [
                AXNode(role: "AXGroup", identifier: "AXNotificationListItems", children: nodes)])])])
        guard case .panelOpen(let ids) = BannerScanner.scan(windows: [panel]) else { return XCTFail("open panel not recognized") }
        XCTAssertEqual(ids.count, nodes.count)
    }

    func testFixturesHoldNoContent() throws {
        let allowed = #"^(title|subtitle|body|header|text)-\d+$|^redacted-\d+$|^\d+[smhd] ago$|^(TIME SENSITIVE|now|stacked|from iPhone)$"#
        for (name, f) in try fixtures() {
            func check(_ n: BannerFixture.Node, isRoot: Bool) {
                if let v = n.value { XCTAssertNotNil(v.range(of: allowed, options: .regularExpression), "\(name): value \(v)") }
                if let d = n.desc, !d.isEmpty {
                    var parts = d.components(separatedBy: ", ")
                    if isRoot, let app = f.expect.app, let i = parts.firstIndex(where: { NotificationParser.clean($0) == app || app.contains(NotificationParser.clean($0)) }) {
                        parts.removeSubrange(0...i)
                    }
                    for p in parts { XCTAssertNotNil(p.range(of: allowed, options: .regularExpression), "\(name): desc part \(p)") }
                }
                if let id = n.identifier { XCTAssertFalse(id.contains("@"), "\(name): identifier \(id)") }
                n.children.forEach { check($0, isRoot: false) }
            }
            check(f.node, isRoot: true)
        }
    }
}
