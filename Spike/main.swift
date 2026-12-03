// Step 0 feasibility spike: observe com.apple.notificationcenterui via Accessibility,
// dump the AX tree when something appears, parse banner text, optionally dismiss it.
// Launch via `open` so TCC attributes permissions to this bundle, not the terminal.
import AppKit
import ApplicationServices

let args = CommandLine.arguments
let logPath = args.firstIndex(of: "--log").map { args[$0 + 1] } ?? NSHomeDirectory() + "/Library/Logs/Atha/spike.log"
let shouldDismiss = args.contains("--dismiss")
try? FileManager.default.createDirectory(atPath: (logPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
FileManager.default.createFile(atPath: logPath, contents: nil)
let logHandle = FileHandle(forWritingAtPath: logPath)!

func log(_ s: String) {
    let line = String(format: "[%.3f] ", Date().timeIntervalSince1970) + s + "\n"
    logHandle.write(line.data(using: .utf8)!)
    FileHandle.standardOutput.write(line.data(using: .utf8)!)
}

func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
}
func str(_ el: AXUIElement, _ name: String) -> String? { attr(el, name) as? String }
func children(_ el: AXUIElement) -> [AXUIElement] { (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func actions(_ el: AXUIElement) -> [String] {
    var names: CFArray?
    return AXUIElementCopyActionNames(el, &names) == .success ? (names as? [String] ?? []) : []
}

func dump(_ el: AXUIElement, depth: Int = 0, into out: inout [String]) {
    guard depth < 15 else { return }
    let pad = String(repeating: "  ", count: depth)
    var parts = [str(el, kAXRoleAttribute) ?? "?"]
    if let s = str(el, kAXSubroleAttribute) { parts.append("sub=\(s)") }
    if let s = str(el, kAXIdentifierAttribute), !s.isEmpty { parts.append("id=\(s)") }
    if let s = str(el, kAXTitleAttribute), !s.isEmpty { parts.append("title=\(s.debugDescription)") }
    if let s = str(el, kAXDescriptionAttribute), !s.isEmpty { parts.append("desc=\(s.debugDescription)") }
    if let s = str(el, kAXValueAttribute), !s.isEmpty { parts.append("value=\(s.debugDescription)") }
    let acts = actions(el)
    if !acts.isEmpty { parts.append("actions=\(acts.map { $0.replacingOccurrences(of: "\n", with: "|") })") }
    out.append(pad + parts.joined(separator: " "))
    for c in children(el) { dump(c, depth: depth + 1, into: &out) }
}

/// Banner candidates: any element whose subrole mentions Notification, or that exposes a Close action.
func findBanners(_ el: AXUIElement, depth: Int = 0, into out: inout [AXUIElement]) {
    guard depth < 15 else { return }
    let sub = str(el, kAXSubroleAttribute) ?? ""
    if sub.contains("Notification") || actions(el).contains(where: { $0.contains("Name:Close") }) {
        out.append(el)
    }
    for c in children(el) { findBanners(c, depth: depth + 1, into: &out) }
}

func texts(_ el: AXUIElement, into out: inout [String]) {
    if str(el, kAXRoleAttribute) == kAXStaticTextRole as String, let v = str(el, kAXValueAttribute), !v.isEmpty { out.append(v) }
    for c in children(el) { texts(c, into: &out) }
}

guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
    log("FATAL: notificationcenterui not running"); exit(1)
}
let ncPid = nc.processIdentifier
let appEl = AXUIElementCreateApplication(ncPid)
log("spike start: macOS \(ProcessInfo.processInfo.operatingSystemVersionString), NC pid=\(ncPid), dismiss=\(shouldDismiss), log=\(logPath)")

var lastSignature = ""
var handled = Set<String>()

func scan(reason: String) {
    let t0 = Date()
    let windows = (attr(appEl, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    var tree: [String] = []
    for w in windows { dump(w, into: &tree) }
    let sig = tree.joined(separator: "\n")
    guard sig != lastSignature else { return }
    lastSignature = sig
    log("---- change via \(reason): \(windows.count) window(s), dump took \(Int(Date().timeIntervalSince(t0) * 1000))ms ----\n" + sig)

    var banners: [AXUIElement] = []
    for w in windows { findBanners(w, into: &banners) }
    for b in banners {
        var t: [String] = []; texts(b, into: &t)
        let desc = str(b, kAXDescriptionAttribute) ?? ""
        let key = desc + "|" + t.joined(separator: "|")
        log("BANNER sub=\(str(b, kAXSubroleAttribute) ?? "-") desc=\(desc.debugDescription) texts=\(t) actions=\(actions(b).map { $0.replacingOccurrences(of: "\n", with: "|") })")
        guard shouldDismiss, !handled.contains(key) else { continue }
        handled.insert(key)
        let closeAction = actions(b).first(where: { $0.contains("Name:Close") }) ?? actions(b).first(where: { $0.lowercased().contains("close") })
        if let a = closeAction {
            let r = AXUIElementPerformAction(b, a as CFString)
            log("DISMISS via \(a.replacingOccurrences(of: "\n", with: "|")) -> \(r.rawValue) (\(r == .success ? "success" : "error")) latency-from-scan=\(Int(Date().timeIntervalSince(t0) * 1000))ms")
        } else {
            log("DISMISS: no close action on this element")
        }
    }
}

let observerCallback: AXObserverCallback = { _, element, notification, _ in
    scan(reason: "AX:\(notification as String)")
}

func startObserving() {
    var observer: AXObserver?
    let err = AXObserverCreate(ncPid, observerCallback, &observer)
    guard err == .success, let obs = observer else { log("AXObserverCreate failed: \(err.rawValue)"); return }
    for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXUIElementDestroyedNotification,
              kAXLayoutChangedNotification, kAXFocusedUIElementChangedNotification, kAXValueChangedNotification] {
        let r = AXObserverAddNotification(obs, appEl, n as CFString, nil)
        log("observe \(n): \(r.rawValue)")
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    // Keep a reference alive.
    objc_setAssociatedObject(NSApplication.shared, "obs", obs, .OBJC_ASSOCIATION_RETAIN)
    // Polling fallback, to compare against observer delivery.
    Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in scan(reason: "poll") }
    scan(reason: "initial")
    if let i = args.firstIndex(of: "--open-nc-after"), let secs = Double(args[i + 1]) {
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { openNotificationCenter() }
        DispatchQueue.main.asyncAfter(deadline: .now() + secs + 4) { openNotificationCenter() } // toggle closed
    }
}

/// Press the menu bar clock (owned by ControlCenter) to toggle the Notification Center panel.
func openNotificationCenter() {
    guard let cc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else { log("no controlcenter"); return }
    let ccEl = AXUIElementCreateApplication(cc.processIdentifier)
    guard let bar = attr(ccEl, kAXExtrasMenuBarAttribute) else { log("no extras menu bar"); return }
    for item in children(bar as! AXUIElement) {
        let ident = str(item, kAXIdentifierAttribute) ?? ""; let d = str(item, kAXDescriptionAttribute) ?? ""
        log("menu extra: id=\(ident) desc=\(d)")
        if ident.lowercased().contains("clock") || d.lowercased().contains("clock") {
            log("pressing clock -> \(AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue)"); return
        }
    }
}

NSApplication.shared.setActivationPolicy(.accessory)
let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
if AXIsProcessTrustedWithOptions(opts) {
    log("Accessibility: trusted")
    startObserving()
} else {
    log("Accessibility: NOT trusted. Waiting for permission (System Settings > Privacy & Security > Accessibility)...")
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
        if AXIsProcessTrusted() { t.invalidate(); log("Accessibility: trusted now"); startObserving() }
    }
}
NSApplication.shared.run()
