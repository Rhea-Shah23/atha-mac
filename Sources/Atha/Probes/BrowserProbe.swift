import AppKit
import AthaCore
import Foundation

/// Reads the active tab of the frontmost supported browser through AppleScript, and immediately reduces
/// it to a host (Categorizer.domain). The URL and title never leave this file except the title going to the
/// domain labeler's one-off request. If a window's privacy cannot be determined it is treated as private.
final class BrowserProbe: @unchecked Sendable {
    enum Kind { case chromium, arc, safari }
    struct Browser { let bundleID: String; let name: String; let kind: Kind }

    /// Chromium browsers share Chrome's scripting dictionary (`mode` is "normal" or "incognito").
    static let supported: [String: Browser] = [
        "com.google.Chrome": Browser(bundleID: "com.google.Chrome", name: "Google Chrome", kind: .chromium),
        "com.brave.Browser": Browser(bundleID: "com.brave.Browser", name: "Brave", kind: .chromium),
        "ai.perplexity.comet": Browser(bundleID: "ai.perplexity.comet", name: "Comet", kind: .chromium),
        "company.thebrowser.Browser": Browser(bundleID: "company.thebrowser.Browser", name: "Arc", kind: .arc),
        "com.apple.Safari": Browser(bundleID: "com.apple.Safari", name: "Safari", kind: .safari),
    ]

    enum Permission: String { case granted, denied, notDetermined, notRunning, unknown }

    struct Reading {
        let domain: String?
        let isPrivate: Bool
        /// Only for the domain labeler; not stored.
        let title: String?
        let error: String?
    }

    private let queue = DispatchQueue(label: "com.atha.mac.browser-probe")
    private var scripts: [String: NSAppleScript] = [:]
    private var permissionCache: [String: (Permission, Date)] = [:]
    private let cacheLock = NSLock()

    // MARK: permission

    /// Automation permission for one browser. `ask: true` shows the macOS prompt (blocks until answered),
    /// so call it off the main thread.
    func permission(_ bundleID: String, ask: Bool) -> Permission {
        if !ask, let (p, at) = cacheLock.withLock({ permissionCache[bundleID] }), Date().timeIntervalSince(at) < 60 { return p }
        var addr = AEAddressDesc()
        let status: OSStatus = bundleID.withCString { ptr in
            guard AECreateDesc(typeApplicationBundleID, ptr, strlen(ptr), &addr) == noErr else { return OSStatus(-1) }
            defer { AEDisposeDesc(&addr) }
            return AEDeterminePermissionToAutomateTarget(&addr, typeWildCard, typeWildCard, ask)
        }
        let p: Permission
        switch status {
        case noErr: p = .granted
        case OSStatus(errAEEventNotPermitted): p = .denied
        case OSStatus(errAEEventWouldRequireUserConsent): p = .notDetermined
        case OSStatus(procNotFound): p = .notRunning
        default: p = .unknown
        }
        cacheLock.withLock { permissionCache[bundleID] = (p, Date()) }
        return p
    }

    func invalidatePermissionCache() { cacheLock.withLock { permissionCache.removeAll() } }

    // MARK: reading

    /// Reads the front window's active tab. Calls back on the probe queue. Never prompts: if permission
    /// is not granted the reading is empty.
    func read(_ bundleID: String, completion: @escaping @Sendable (Reading) -> Void) {
        queue.async { [self] in
            guard let browser = Self.supported[bundleID] else { return completion(Reading(domain: nil, isPrivate: false, title: nil, error: "unsupported")) }
            guard permission(bundleID, ask: false) == .granted else {
                return completion(Reading(domain: nil, isPrivate: false, title: nil, error: "no automation permission"))
            }
            let script = scripts[bundleID] ?? NSAppleScript(source: Self.source(browser))!
            scripts[bundleID] = script
            var err: NSDictionary?
            let out = script.executeAndReturnError(&err)
            if let err {
                let code = err[NSAppleScript.errorNumber] as? Int ?? 0
                if code == -1743 { invalidatePermissionCache() }
                return completion(Reading(domain: nil, isPrivate: false, title: nil, error: "AppleScript error \(code)"))
            }
            var reading = Self.interpret(out, kind: browser.kind)
            // Safari: AppleScript cannot tell private windows apart, so ask the AX-based check.
            // Unknown (nil) means private.
            if browser.kind == .safari, !reading.isPrivate, SafariPrivacy.frontWindowIsPrivate() != false {
                reading = Reading(domain: nil, isPrivate: true, title: nil, error: nil)
            }
            completion(reading)
        }
    }

    static func interpret(_ out: NSAppleEventDescriptor, kind: Kind) -> Reading {
        guard out.numberOfItems >= 3 else { return Reading(domain: nil, isPrivate: false, title: nil, error: "no window") }
        let flag = out.atIndex(1)?.stringValue ?? ""
        let url = out.atIndex(2)?.stringValue ?? ""
        let title = out.atIndex(3)?.stringValue
        // Unknown privacy counts as private.
        let isPrivate: Bool
        switch kind {
        case .chromium: isPrivate = flag != "normal"
        case .arc: isPrivate = flag != "false"
        case .safari: isPrivate = flag != "normal"
        }
        if isPrivate { return Reading(domain: nil, isPrivate: true, title: nil, error: nil) }
        return Reading(domain: Categorizer.domain(fromURL: url, privateWindow: false), isPrivate: false, title: title, error: nil)
    }

    static func source(_ b: Browser) -> String {
        switch b.kind {
        case .chromium:
            return """
            tell application id "\(b.bundleID)"
                if (count of windows) = 0 then return {}
                set w to front window
                return {mode of w as text, URL of active tab of w, title of active tab of w}
            end tell
            """
        case .arc:
            // Arc exposes `incognito` on windows; if it does not, the try fails and the window counts as private.
            return """
            tell application id "\(b.bundleID)"
                if (count of windows) = 0 then return {}
                set w to front window
                set p to "unknown"
                try
                    set p to (incognito of w) as text
                end try
                return {p, URL of active tab of w, title of active tab of w}
            end tell
            """
        case .safari:
            // Safari has no scripting property for private windows. See SafariPrivacy for how this is decided.
            return """
            tell application id "\(b.bundleID)"
                if (count of windows) = 0 then return {}
                set d to front document
                return {"normal", URL of d, name of d}
            end tell
            """
        }
    }
}
