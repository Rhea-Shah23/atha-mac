import AppKit
import ApplicationServices
import AthaCore

/// Developer mode only: commands posted as a distributed notification, so tests can drive the running app
/// from a terminal. Output goes to ~/Library/Logs/Atha/debug.txt and holds structure and booleans only:
/// never titles, URLs or text values.
@MainActor
enum DebugHooks {
    static let name = Notification.Name("com.atha.mac.debug")
    nonisolated static var output: URL { AthaLog.shared.directory.appendingPathComponent("debug.txt") }

    static func install(model: AppModel) {
        guard DevMode.isOn else { return }
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { [weak model] note in
            let cmd = note.object as? String ?? ""
            MainActor.assumeIsolated {
                guard let model else { return }
                run(cmd, model: model)
            }
        }
        AthaLog.shared.debug("debug hooks: listening (developer mode)")
    }

    nonisolated static func write(_ lines: [String]) {
        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(to: output, atomically: true, encoding: .utf8)
    }

    static func run(_ cmd: String, model: AppModel) {
        switch cmd {
        case "safari-probe": safariProbe()
        case "front-window-ax": frontWindowAX()
        case "browser-read":
            guard let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return }
            model.sampler.browser.read(front) { r in
                write(["browser-read \(front): private=\(r.isPrivate) hasDomain=\(r.domain != nil) error=\(r.error ?? "-")",
                       "category=\(r.domain.flatMap { Categorizer.listedCategory($0, ActivitySettings())?.rawValue } ?? "unlisted/none")"])
            }
        case "state":
            let f = model.focus
            write(["state=\(f.state.rawValue) score=\(String(format: "%.2f", f.score)) candidate=\(f.candidate.rawValue)",
                   "calendar=\(model.sampler.calendar.status) macFocus=\(model.sampler.macFocus.status) focused=\(model.sampler.macFocus.isFocused().map { "\($0)" } ?? "unavailable") calendarNow=\(model.sampler.calendar.snapshot())",
                   "sample: front=\(model.sampler.lastSample?.frontmostBundleID ?? "-") appCat=\(model.sampler.lastSample?.appCategory.rawValue ?? "-") tabCat=\(model.sampler.lastSample?.tabCategory?.rawValue ?? "-") private=\(model.sampler.lastSample?.privateWindow ?? false) idle=\(Int(model.sampler.lastSample?.secondsSinceInput ?? -1))"])
        case "capture-history":
            model.captureHistoryFixtures { n in write(["captured \(n) history items to \(FixtureCapture.directory.path)"]) }
        default:
            write(["unknown command \(cmd)"])
        }
    }

    /// Counts and comparisons only, to learn how Safari exposes private windows to AppleScript.
    static func safariProbe() {
        let src = """
        tell application id "com.apple.Safari"
            set wc to count of windows
            set dc to count of documents
            set same to "n/a"
            try
                set same to ((name of front window) is (name of front document)) as text
            end try
            set tabsInFront to -1
            try
                set tabsInFront to count of tabs of front window
            end try
            return {wc, dc, same, tabsInFront}
        end tell
        """
        DispatchQueue.global().async {
            var err: NSDictionary?
            let out = NSAppleScript(source: src)?.executeAndReturnError(&err)
            let line: String
            if let err { line = "safari-probe error \(err[NSAppleScript.errorNumber] ?? "?")" } else if let out {
                line = "safari-probe windows=\(out.atIndex(1)?.int32Value ?? -1) documents=\(out.atIndex(2)?.int32Value ?? -1) frontWindowNameMatchesFrontDocument=\(out.atIndex(3)?.stringValue ?? "?") tabsInFrontWindow=\(out.atIndex(4)?.int32Value ?? -2)"
            } else { line = "safari-probe no output" }
            DispatchQueue.main.async { write([line]) }
        }
    }

    /// AX structure of the frontmost window: roles, subroles, identifiers, attribute names, booleans.
    /// Text attributes are reduced to their length.
    static func frontWindowAX() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        guard let w = BannerMonitor.attr(el, kAXFocusedWindowAttribute) else { write(["no focused window"]); return }
        var lines = ["front-window-ax \(app.bundleIdentifier ?? "?")"]
        func dump(_ e: AXUIElement, depth: Int) {
            guard depth <= 5, lines.count < 400 else { return }
            var names: CFArray?
            AXUIElementCopyAttributeNames(e, &names)
            let attrs = (names as? [String]) ?? []
            var parts = [BannerMonitor.str(e, kAXRoleAttribute) ?? "?"]
            if let s = BannerMonitor.str(e, kAXSubroleAttribute) { parts.append("sub=\(s)") }
            if let s = BannerMonitor.str(e, kAXIdentifierAttribute), !s.isEmpty { parts.append("id=\(s)") }
            for a in attrs where ![kAXChildrenAttribute, kAXParentAttribute, kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute].contains(a) {
                guard let v = BannerMonitor.attr(e, a) else { continue }
                if CFGetTypeID(v) == CFBooleanGetTypeID() { parts.append("\(a)=\((v as! Bool))") }
                else if let s = v as? String { if !s.isEmpty { parts.append("\(a).len=\(s.count)") } }
            }
            lines.append(String(repeating: "  ", count: depth) + parts.joined(separator: " "))
            for c in (BannerMonitor.attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { dump(c, depth: depth + 1) }
        }
        dump(w as! AXUIElement, depth: 0)
        write(lines)
    }
}
