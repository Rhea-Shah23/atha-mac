import AppKit
import ApplicationServices
import AthaCore
import SwiftUI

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
        case "sampler-stop": model.sampler.stop(); write(["sampler stopped"])
        case "sampler-start": model.sampler.start(); write(["sampler started"])
        case "monitor-stop": model.debugStopMonitor(); write(["monitor stopped"])
        case "monitor-start": model.debugStartMonitor(); write(["monitor started"])
        case "probe-timing":
            let sampler = model.sampler!
            DispatchQueue.global().async {
                func time(_ name: String, _ f: () -> Void) -> String {
                    let clock = ContinuousClock()
                    var cpu = rusage(); getrusage(RUSAGE_SELF, &cpu)
                    let c0 = Double(cpu.ru_utime.tv_sec) + Double(cpu.ru_utime.tv_usec) / 1e6 + Double(cpu.ru_stime.tv_sec) + Double(cpu.ru_stime.tv_usec) / 1e6
                    let d = clock.measure { for _ in 0..<20 { f() } }
                    getrusage(RUSAGE_SELF, &cpu)
                    let c1 = Double(cpu.ru_utime.tv_sec) + Double(cpu.ru_utime.tv_usec) / 1e6 + Double(cpu.ru_stime.tv_sec) + Double(cpu.ru_stime.tv_usec) / 1e6
                    return String(format: "%@: wall %.2f ms, cpu %.2f ms per call", name, Double(d.components.attoseconds) / 1e16 / 20 + Double(d.components.seconds) * 1000 / 20, (c1 - c0) * 1000 / 20)
                }
                let lines = [
                    time("gatherSignals(light)") { _ = ContextDetector.gatherSignals(includeWindows: false) },
                    time("gatherSignals(full)") { _ = ContextDetector.gatherSignals(includeWindows: true) },
                    time("runningApplications") { _ = NSWorkspace.shared.runningApplications.count },
                    time("micInUse") { _ = ContextDetector.micInUse() },
                    time("cameraInUse") { _ = ContextDetector.cameraInUse() },
                    time("displays") { _ = ContextDetector.displays() },
                    time("macFocus") { _ = sampler.macFocus.isFocused() },
                    time("calendar(cached)") { _ = sampler.calendar.snapshot() },
                    time("eventSource x6") { for t in [CGEventType.keyDown, .scrollWheel, .leftMouseDown, .rightMouseDown, .mouseMoved, CGEventType(rawValue: ~0)!] { _ = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: t) } },
                ]
                write(lines)
            }
        case "login-on": LoginItem.setEnabled(true); write(["login item: \(LoginItem.statusText)"])
        case "login-off": LoginItem.setEnabled(false); write(["login item: \(LoginItem.statusText)"])
        case "login-status": write(["login item: \(LoginItem.statusText) agent=\(LoginItem.launchedByAgent) pid=\(ProcessInfo.processInfo.processIdentifier)"])
        case "setup":
            Task { await model.setup.refresh(); write(model.setup.items.map { "\($0.id): \($0.status) \($0.detail)" } + ["revoked: \(model.setup.revoked)"]) }
        case "quit": NSApp.terminate(nil)
        case "mark-latest-wrong": model.markLatestShownWrong(); write(["marked latest shown wrong"])
        case "close-windows": NSApp.windows.filter { $0.isVisible && $0.title.contains("Atha") }.forEach { $0.close() }
        case "demo-seed":
            guard UserDefaults.standard.string(forKey: "demoDatabasePath") != nil, let store = model.store else {
                write(["refusing: not running on a demo database"]); return
            }
            do { try DemoData.seed(store); model.refresh(); model.refreshLearning(); write(["seeded demo data"]) } catch { write(["seed failed: \(error)"]) }
        case "demo-focus":
            let (points, final) = DemoData.timeline()
            model.debugSetFocus(final)
            model.sampler.debugSetTimeline(points)
            write([String(format: "demo focus: %@ %.2f", final.state.rawValue, final.score)])
        case "render-screenshots":
            guard UserDefaults.standard.string(forKey: "demoDatabasePath") != nil else { write(["refusing: not running on a demo database"]); return }
            model.reviewFilter = .all
            model.refreshReview()
            let firstHeld = model.reviewRows.first { $0.decision.action == .hold && $0.decision.source == .classifier }?.id
            model.digestVisible = true
            let jobs: [ScreenshotRenderer.Job] = [
                .init(name: "menu-panel", size: nil, width: 360, delay: 1.0, view: AnyView(MenuPanel(model: model, expandWhy: true, showDeveloper: false))),
                .init(name: "review", size: CGSize(width: 1240, height: 700), width: 0, delay: 1.5,
                      view: AnyView(ReviewView(model: model, initialSelection: firstHeld))),
                .init(name: "digest", size: CGSize(width: 760, height: 760), width: 0, delay: 6.0, view: AnyView(DigestView(model: model))),
                .init(name: "signals", size: CGSize(width: 980, height: 820), width: 0, delay: 2.0, view: AnyView(SignalsView(model: model))),
                .init(name: "stats", size: CGSize(width: 900, height: 720), width: 0, delay: 2.0, view: AnyView(StatsView(model: model))),
                .init(name: "thresholds", size: CGSize(width: 620, height: 520), width: 0, delay: 1.0, view: AnyView(ThresholdSettings(model: model))),
            ]
            ScreenshotRenderer.run(jobs) { names in write(["rendered \(names) to \(ScreenshotRenderer.directory.path)"]) }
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
