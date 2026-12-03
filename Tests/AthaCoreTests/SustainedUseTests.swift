import Darwin
import XCTest
@testable import AthaCore

/// 500 banners through the real scanner, parser, pipeline and SQLite store (mock classifier).
@MainActor
final class SustainedUseTests: XCTestCase {
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    func window(_ i: Int) -> AXNode {
        let apps = ["Slack", "Mail", "Messages", "Discord", "Calendar", "GitHub", "Shopping"]
        let app = apps[i % apps.count]
        let banner = AXNode(role: "AXGroup", subrole: i % 9 == 0 ? "AXNotificationCenterBannerStack" : "AXNotificationCenterBanner",
                            identifier: "banner-\(i)", desc: "\(app), Sender \(i % 13), Message number \(i) with some text",
                            actions: ["AXPress", "Name:Close\nTarget:0x0\nSelector:(null)", "Name:Clear All\nTarget:0x0\nSelector:(null)"],
                            children: [AXNode(role: "AXStaticText", identifier: "title", value: "Sender \(i % 13)"),
                                       AXNode(role: "AXStaticText", identifier: "body", value: "Message number \(i) with some text"),
                                       AXNode(role: "AXStaticText", value: "now")])
        return AXNode(role: "AXWindow", subrole: "AXSystemDialog", title: "Notification Center",
                      children: [AXNode(role: "AXGroup", children: [AXNode(role: "AXScrollArea", children: [banner])])])
    }

    func run(mode: OperatingMode, count: Int) async throws -> (recorded: Int, dismissals: Int, growthMB: Double) {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("atha-soak-\(UUID()).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try Store(path: path)
        var s = AppSettings(); s.mode = mode
        var dismissals = 0
        let provider = MockProvider(json: #"{"action":"hold","importance":2,"related_to_current_task":false,"reason":"Low priority."}"#)
        let p = BannerProcessor(store: store, log: nil, settings: { s }, provider: { provider },
                                context: { var c = ContextSnapshot(frontmostApp: "Xcode"); c.focusState = .deepFocus; c.focusScore = 0.8; return c },
                                dismiss: { _ in dismissals += 1; return true })
        p.examples = { n, st in FeedbackExamples.select(for: n, state: st, from: []) }
        func feed(_ range: Range<Int>) async {
            for i in range {
                guard case .banners(let found) = BannerScanner.scan(windows: [window(i)]) else { return XCTFail("scan \(i)") }
                for c in found { await p.process(c) }
            }
        }
        await feed(0..<50)                 // warm up allocations and sqlite caches
        let before = Self.footprintMB()
        await feed(50..<(50 + count))
        let after = Self.footprintMB()
        XCTAssertEqual(p.unrecognizedCount, 0)
        XCTAssertEqual(p.processedCount, 50 + count)
        return (try store.recent(limit: 10_000).count, dismissals, after - before)
    }

    func testFiveHundredBannersInShadowMode() async throws {
        let r = try await run(mode: .shadow, count: 500)
        print("soak(shadow): recorded \(r.recorded) of 550, dismissals \(r.dismissals), memory growth \(String(format: "%.1f", r.growthMB)) MB")
        XCTAssertEqual(r.recorded, 550, "no missed banners")
        XCTAssertEqual(r.dismissals, 0, "shadow mode never dismisses")
        XCTAssertLessThan(r.growthMB, 15, "no runaway memory growth")
    }

    func testFiveHundredBannersInActiveMode() async throws {
        let r = try await run(mode: .active, count: 500)
        print("soak(active): recorded \(r.recorded) of 550, dismissals \(r.dismissals), memory growth \(String(format: "%.1f", r.growthMB)) MB")
        XCTAssertEqual(r.recorded, 550)
        XCTAssertEqual(r.dismissals, 550)
        XCTAssertLessThan(r.growthMB, 15)
    }
}
