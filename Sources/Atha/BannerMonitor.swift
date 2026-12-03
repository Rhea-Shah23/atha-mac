import AppKit
import ApplicationServices
import AthaCore

/// Watches com.apple.notificationcenterui through Accessibility and reports each new banner once.
/// Detection uses AX notifications plus a 250 ms poll: the spike showed some banners arrive without
/// an AXCreated event when the Notification Center window is already on screen.
@MainActor
final class BannerMonitor {
    nonisolated static let ncBundleID = "com.apple.notificationcenterui"

    var onBanner: ((BannerCandidate) -> Void)?
    /// Whether the last attempt to read Notification Center's windows worked. Feeds the health warning.
    var onReadResult: ((Bool) -> Void)?
    private(set) var isRunning = false

    private var ncPid: pid_t = 0
    private var appElement: AXUIElement?
    private var observer: AXObserver?
    private var pollTimer: Timer?
    /// Banner id -> when it was last seen and its text, so updates in place are noticed.
    private var seen: [String: (at: Date, content: String)] = [:]
    private var panelWasOpen = false
    private var launchObserverAdded = false
    private let log = AthaLog.shared

    func start() {
        guard !isRunning else { return }
        guard AXIsProcessTrusted() else { log.debug("monitor: not starting, Accessibility not granted"); return }
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: Self.ncBundleID).first else {
            log.debug("monitor: notificationcenterui not running; retrying in 2s")
            onReadResult?(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
            return
        }
        ncPid = nc.processIdentifier
        let app = AXUIElementCreateApplication(ncPid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        appElement = app

        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let monitor = Unmanaged<BannerMonitor>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.scan() }
        }
        if AXObserverCreate(ncPid, callback, &obs) == .success, let obs {
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification,
                      kAXUIElementDestroyedNotification] {
                AXObserverAddNotification(obs, app, n as CFString, refcon)
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            observer = obs
        } else {
            log.debug("monitor: AXObserverCreate failed; relying on polling")
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scan() }
        }
        // Restart if Notification Center relaunches (new pid).
        if !launchObserverAdded { launchObserverAdded = true; addLaunchObserver() }
        isRunning = true
        log.debug("monitor: started on notificationcenterui pid \(ncPid)")
        scan()
    }

    private func addLaunchObserver() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil,
                                                          queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.ncBundleID else { return }
            MainActor.assumeIsolated { self?.restart() }
        }
    }

    func stop() {
        pollTimer?.invalidate(); pollTimer = nil
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil; appElement = nil; isRunning = false
    }

    private func restart() { log.debug("monitor: Notification Center relaunched; restarting"); stop(); start() }

    // MARK: scanning

    private func scan() {
        guard let app = appElement else { return }
        var raw: AnyObject?
        let err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw)
        // .noValue / .attributeUnsupported just mean "no windows right now"; anything else means we can't read NC.
        let readable = err == .success || err == .noValue || err == .attributeUnsupported
        onReadResult?(readable)
        if err == .invalidUIElement { restart(); return }
        let windows = (raw as? [AXUIElement]) ?? []
        // Cheap pre-filter: widget windows never hold notifications; only walk Notification Center windows.
        let ncWindows = windows.filter { Self.str($0, kAXSubroleAttribute) == "AXSystemDialog" || Self.str($0, kAXTitleAttribute) == "Notification Center" }
        if ncWindows.isEmpty { panelWasOpen = false; return }

        let nodes = ncWindows.map { snapshot($0, depth: 0, inNotification: false) }
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value.at) < 600 }

        switch BannerScanner.scan(windows: nodes) {
        case .panelOpen(let ids):
            if !panelWasOpen { log.debug("monitor: Notification Center panel is open; leaving its \(ids.count) item(s) alone") }
            panelWasOpen = true
            ids.forEach { seen[$0] = (now, seen[$0]?.content ?? "") }
        case .banners(let candidates):
            panelWasOpen = false
            for c in candidates {
                let key = c.contentKey
                if let prior = seen[c.bannerID], prior.content == key || prior.content.isEmpty { continue }
                seen[c.bannerID] = (now, key)
                onBanner?(c)
            }
        }
    }

    /// Converts the AX subtree to plain AXNodes. Action names are only fetched for notification elements.
    private func snapshot(_ el: AXUIElement, depth: Int, inNotification: Bool) -> AXNode {
        let role = Self.str(el, kAXRoleAttribute) ?? "?"
        let subrole = Self.str(el, kAXSubroleAttribute)
        var node = AXNode(role: role, subrole: subrole, identifier: Self.str(el, kAXIdentifierAttribute),
                          title: depth == 0 ? Self.str(el, kAXTitleAttribute) : nil,
                          desc: Self.str(el, kAXDescriptionAttribute),
                          value: role == "AXStaticText" ? Self.str(el, kAXValueAttribute) : nil, ref: el)
        if node.isNotification {
            var names: CFArray?
            if AXUIElementCopyActionNames(el, &names) == .success { node.actions = (names as? [String]) ?? [] }
        }
        // Widgets subtree is large and irrelevant.
        if subrole == "AXOpaqueProviderGrid" || depth > 12 { return node }
        let kids = (Self.attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        node.children = kids.map { snapshot($0, depth: depth + 1, inNotification: inNotification || node.isNotification) }
        return node
    }

    /// Snapshot of every Notification Center window, for fixture capture.
    func snapshotWindows() -> [AXNode] {
        guard let app = appElement else { return [] }
        return ((Self.attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []).map { snapshot($0, depth: 0, inNotification: false) }
    }

    // MARK: dismissal

    /// Presses the banner's Close action. If the element went stale, finds it again by id and retries once.
    @discardableResult
    func dismiss(_ c: BannerCandidate) -> Bool {
        if let ref = c.ref, let action = c.closeAction {
            let r = AXUIElementPerformAction(ref as! AXUIElement, action as CFString)
            if r == .success { return true }
            log.debug("dismiss: \(c.bannerID) first attempt failed (\(r.rawValue)); re-locating")
        }
        guard let app = appElement else { return false }
        let windows = ((Self.attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []).map { snapshot($0, depth: 0, inNotification: false) }
        guard case .banners(let fresh) = BannerScanner.scan(windows: windows),
              let match = fresh.first(where: { $0.bannerID == c.bannerID }),
              let ref = match.ref, let action = match.closeAction
        else { log.debug("dismiss: \(c.bannerID) no longer on screen"); return false }
        return AXUIElementPerformAction(ref as! AXUIElement, action as CFString) == .success
    }

    // MARK: AX helpers

    nonisolated static func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }
    nonisolated static func str(_ el: AXUIElement, _ name: String) -> String? { attr(el, name) as? String }
}
