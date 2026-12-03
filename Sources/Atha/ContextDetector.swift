import AppKit
import ApplicationServices
import AthaCore
import CoreAudio
import CoreGraphics
import CoreMediaIO
import ScreenCaptureKit

/// Gathers raw context signals from the system. Interpretation lives in AthaCore.ContextEvaluator.
/// All probes are cheap (no permissions beyond Accessibility) except the optional screenshot.
enum ContextDetector {
    /// `includeWindows: false` skips reading the watched apps' window titles (the costly part); callers reuse
    /// the previous titles instead.
    static func gatherSignals(includeWindows: Bool = true) -> RawContextSignals {
        let ws = NSWorkspace.shared
        let front = ws.frontmostApplication
        var s = RawContextSignals()
        s.frontmostBundleID = front?.bundleIdentifier
        s.frontmostAppName = front?.localizedName
        // The full app list is only needed with window titles (meeting-app presence); skip it otherwise.
        let running = includeWindows ? ws.runningApplications : []
        s.runningBundleIDs = Set(running.compactMap(\.bundleIdentifier))

        if let front {
            let el = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.15)
            if let win = BannerMonitor.attr(el, kAXFocusedWindowAttribute) {
                let w = win as! AXUIElement
                s.frontmostWindowTitle = BannerMonitor.str(w, kAXTitleAttribute)
                s.frontmostWindowCoversScreen = (BannerMonitor.attr(w, "AXFullScreen") as? Bool ?? false) || coversAScreen(w)
            }
        }

        // Window titles of apps that can tell us about meetings, sharing, or presenting.
        let watched = ContextEvaluator.watchedBundleIDs
        for app in running where includeWindows && app.bundleIdentifier.map(watched.contains) == true {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.15)
            for w in (BannerMonitor.attr(el, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
                let title = BannerMonitor.str(w, kAXTitleAttribute) ?? ""
                if !title.isEmpty {
                    s.windows.append(.init(bundleID: app.bundleIdentifier!, appName: app.localizedName ?? "", title: title))
                }
            }
        }
        s.displays = displays()
        s.micInUse = micInUse()
        return s
    }

    static func coversAScreen(_ w: AXUIElement) -> Bool {
        guard let posV = BannerMonitor.attr(w, kAXPositionAttribute), let sizeV = BannerMonitor.attr(w, kAXSizeAttribute) else { return false }
        var pos = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(posV as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeV as! AXValue, .cgSize, &size)
        let frame = CGRect(origin: pos, size: size)
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.contains { id in
            let b = CGDisplayBounds(id)
            return abs(b.minX - frame.minX) < 2 && abs(b.minY - frame.minY) < 2 && abs(b.width - frame.width) < 2 && abs(b.height - frame.height) < 2
        }
    }

    static func displays() -> [RawContextSignals.Display] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return ids.map { .init(isBuiltin: CGDisplayIsBuiltin($0) != 0, inMirrorSet: CGDisplayIsInMirrorSet($0) != 0) }
    }

    /// True when any process is capturing from the default input device. No permission needed.
    static func micInUse() -> Bool {
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    /// True when any camera is streaming to some process. No permission needed.
    static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == 0, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &devices) == 0 else { return false }
        for d in devices {
            var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var running: UInt32 = 0
            var u: UInt32 = 0
            if CMIOObjectGetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &u, &running) == 0, running != 0 { return true }
        }
        return false
    }

    // MARK: screenshot (ScreenCaptureKit, single window, only when the toggle is on)

    static var screenRecordingGranted: Bool { CGPreflightScreenCaptureAccess() }

    /// JPEG of the frontmost app's largest on-screen window, max 1280 px wide. nil on any failure.
    static func captureFrontmostWindow() async -> Data? {
        guard screenRecordingGranted, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let win = content.windows
                .filter({ $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 50 })
                .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: win)
            let cfg = SCStreamConfiguration()
            let scale = min(1, 1280 / max(win.frame.width, 1))
            cfg.width = Int(win.frame.width * scale)
            cfg.height = Int(win.frame.height * scale)
            cfg.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.6])
        } catch {
            AthaLog.shared.debug("screenshot failed: \(error)")
            return nil
        }
    }
}
