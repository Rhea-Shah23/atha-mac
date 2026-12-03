import AppKit
import ApplicationServices
import AthaCore

/// Developer mode: saves redacted AX snapshots of real banners as test fixtures, in
/// ~/Library/Application Support/Atha/Fixtures. Review them before copying into Tests/.
@MainActor
enum FixtureCapture {
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Atha/Fixtures")
    }
    /// Live capture is on in developer mode when `defaults write com.atha.mac captureFixtures -bool true`.
    static var liveEnabled: Bool { DevMode.isOn && UserDefaults.standard.bool(forKey: "captureFixtures") }

    static func save(_ f: BannerFixture, name: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let safe = name.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        try? enc.encode(f).write(to: directory.appendingPathComponent("\(safe).json"))
    }

    static func captureLive(_ c: BannerCandidate) {
        guard liveEnabled, let node = c.node else { return }
        let f = FixtureRedactor.capture(node, origin: "live", note: c.subrole)
        let stamp = Int(Date().timeIntervalSince1970)
        save(f, name: "live-\(f.expect.app ?? "unknown")-\(stamp)-\(c.bannerID.prefix(6))")
    }

    /// Opens the Notification Center panel, expands history, captures every item, and closes the panel.
    static func captureHistory(snapshot: @escaping () -> [AXNode], completion: @escaping (Int) -> Void) {
        guard toggleNotificationCenter() else { completion(0); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            pressHistoryButton(in: snapshot())
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let items = snapshot().flatMap { $0.notifications() }
                for (i, n) in items.enumerated() {
                    let f = FixtureRedactor.capture(n, origin: "history", note: n.subrole ?? "")
                    save(f, name: "history-\(f.expect.app ?? "unknown")-\(i)")
                }
                _ = toggleNotificationCenter()
                completion(items.count)
            }
        }
    }

    /// The menu bar clock (owned by ControlCenter) toggles the panel.
    @discardableResult
    static func toggleNotificationCenter() -> Bool {
        guard let cc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else { return false }
        let app = AXUIElementCreateApplication(cc.processIdentifier)
        guard let bar = BannerMonitor.attr(app, kAXExtrasMenuBarAttribute) else { return false }
        for item in (BannerMonitor.attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
            let id = BannerMonitor.str(item, kAXIdentifierAttribute) ?? ""
            if id.contains("clock") { return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success }
        }
        return false
    }

    static func pressHistoryButton(in windows: [AXNode]) {
        func find(_ n: AXNode) -> AXNode? {
            if n.identifier == "AXShowHistoryButton" { return n }
            for c in n.children { if let f = find(c) { return f } }
            return nil
        }
        for w in windows {
            if let b = find(w), let ref = b.ref { AXUIElementPerformAction(ref as! AXUIElement, kAXPressAction as CFString); return }
        }
    }
}
