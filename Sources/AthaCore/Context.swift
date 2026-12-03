import Foundation

/// Raw facts gathered by the app's system probes (NSWorkspace, AX window titles, CoreGraphics, CoreAudio).
/// Kept as plain data so the interpretation below is unit-testable.
public struct RawContextSignals: Sendable, Equatable {
    public struct Window: Sendable, Equatable {
        public var bundleID: String
        public var appName: String
        public var title: String
        public init(bundleID: String, appName: String, title: String) {
            self.bundleID = bundleID; self.appName = appName; self.title = title
        }
    }
    public struct Display: Sendable, Equatable {
        public var isBuiltin: Bool
        public var inMirrorSet: Bool
        public init(isBuiltin: Bool, inMirrorSet: Bool) { self.isBuiltin = isBuiltin; self.inMirrorSet = inMirrorSet }
    }

    public var frontmostBundleID: String?
    public var frontmostAppName: String?
    public var frontmostWindowTitle: String?
    /// Frontmost app's focused window is full screen or covers a whole display.
    public var frontmostWindowCoversScreen: Bool
    public var runningBundleIDs: Set<String>
    /// Window titles of meeting apps, browsers and presentation apps (read via Accessibility).
    public var windows: [Window]
    public var displays: [Display]
    /// Some process is capturing from the default input device.
    public var micInUse: Bool

    public init(frontmostBundleID: String? = nil, frontmostAppName: String? = nil, frontmostWindowTitle: String? = nil,
                frontmostWindowCoversScreen: Bool = false, runningBundleIDs: Set<String> = [], windows: [Window] = [],
                displays: [Display] = [Display(isBuiltin: true, inMirrorSet: false)], micInUse: Bool = false) {
        self.frontmostBundleID = frontmostBundleID; self.frontmostAppName = frontmostAppName
        self.frontmostWindowTitle = frontmostWindowTitle; self.frontmostWindowCoversScreen = frontmostWindowCoversScreen
        self.runningBundleIDs = runningBundleIDs; self.windows = windows; self.displays = displays; self.micInUse = micInUse
    }
}

public enum ContextMode: String, Codable, Sendable { case normal, meeting, presenting }

public struct ContextSnapshot: Codable, Sendable, Equatable {
    public var frontmostApp: String?
    // No window title: for browsers it is the page title, which Atha never stores or sends.
    public var meetingApp: String?          // non-nil when a meeting looks active
    public var presentingReason: String?    // non-nil when presenting / mirroring
    public var screenSharingReason: String? // non-nil when a meeting app looks like it is sharing
    public var externalDisplays: Int
    public var mirrored: Bool
    public var hasScreenshot: Bool
    public var overridden: Bool             // set by the Debug "pretend" toggles
    // Focus engine (nil until the first sample).
    public var focusState: FocusState?
    public var focusScore: Double?
    public var appCategory: ActivityCategory?
    /// Category of the active tab; the domain itself is kept only for the Review window, never for private windows.
    public var tabCategory: ActivityCategory?
    public var tabDomain: String?
    public var macFocusOn: Bool?

    public var meetingActive: Bool { meetingApp != nil }
    public var presenting: Bool { presentingReason != nil }
    public var screenSharing: Bool { screenSharingReason != nil }
    public var mode: ContextMode {
        if presenting || screenSharing { return .presenting }
        return meetingActive ? .meeting : .normal
    }

    public init(frontmostApp: String? = nil, meetingApp: String? = nil,
                presentingReason: String? = nil, screenSharingReason: String? = nil, externalDisplays: Int = 0,
                mirrored: Bool = false, hasScreenshot: Bool = false, overridden: Bool = false) {
        self.frontmostApp = frontmostApp; self.meetingApp = meetingApp
        self.presentingReason = presentingReason; self.screenSharingReason = screenSharingReason
        self.externalDisplays = externalDisplays; self.mirrored = mirrored; self.hasScreenshot = hasScreenshot
        self.overridden = overridden
    }

    /// One compact paragraph for the classifier prompt.
    public var promptDescription: String {
        var parts: [String] = []
        parts.append("Frontmost app: \(frontmostApp ?? "unknown")\(appCategory.map { " (\($0.rawValue))" } ?? "")")
        if let t = tabCategory { parts.append("Browser tab category: \(t.rawValue)") }
        if let s = focusState { parts.append("Activity state: \(s.rawValue)") }
        if let sc = focusScore { parts.append(String(format: "Focus score: %.2f (0 free, 1 deep focus)", sc)) }
        parts.append("Mode: \(mode.rawValue)")
        if let m = meetingApp { parts.append("In a meeting (\(m))") }
        if let p = presentingReason { parts.append("Presenting: \(p)") }
        if let s = screenSharingReason { parts.append("Screen sharing: \(s)") }
        parts.append("Local time: \(Self.timeFormatter.string(from: Date()))")
        return parts.joined(separator: ". ") + "."
    }
    static let timeFormatter: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE HH:mm"; return f }()
}

public enum ContextEvaluator {
    public static let meetingApps: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.apple.FaceTime": "FaceTime",
        "com.cisco.webexmeetingsapp": "Webex",
        "Cisco-Systems.Spark": "Webex",
    ]
    public static let browsers: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser", "com.microsoft.edgemac",
        "com.brave.Browser", "org.mozilla.firefox", "com.google.Chrome.canary", "com.vivaldi.Vivaldi",
    ]
    public static let keynote = "com.apple.iWork.Keynote"
    public static let powerpoint = "com.microsoft.Powerpoint"
    /// Apps whose window titles the probe should read.
    public static var watchedBundleIDs: Set<String> {
        Set(meetingApps.keys).union(browsers).union([keynote, powerpoint])
    }

    public static func evaluate(_ s: RawContextSignals, externalDisplayMeansPresenting: Bool) -> ContextSnapshot {
        var snap = ContextSnapshot(frontmostApp: s.frontmostAppName ?? s.frontmostBundleID)
        let mirrored = s.displays.contains { $0.inMirrorSet }
        let external = s.displays.filter { !$0.isBuiltin && !$0.inMirrorSet }.count
        snap.mirrored = mirrored
        snap.externalDisplays = external
        snap.meetingApp = detectMeeting(s)
        snap.screenSharingReason = detectSharing(s)
        snap.presentingReason = detectPresenting(s, mirrored: mirrored, external: external,
                                                 externalMeansPresenting: externalDisplayMeansPresenting)
        return snap
    }

    static func titles(_ s: RawContextSignals, _ ids: Set<String>) -> [RawContextSignals.Window] {
        s.windows.filter { ids.contains($0.bundleID) }
    }

    static func detectMeeting(_ s: RawContextSignals) -> String? {
        for w in s.windows {
            let t = w.title.lowercased()
            switch w.bundleID {
            case "us.zoom.xos":
                if t.hasPrefix("zoom meeting") || t.hasPrefix("zoom webinar") { return "Zoom" }
            case "com.microsoft.teams2", "com.microsoft.teams":
                // e.g. "Meeting in General | Microsoft Teams", "Call with Dana | Microsoft Teams"
                if t.range(of: #"\b(meeting|call)\b"#, options: .regularExpression) != nil,
                   !t.hasPrefix("calendar") { return "Microsoft Teams" }
            case _ where browsers.contains(w.bundleID):
                // Active Meet tab titles look like "Meet - abc-defg-hij" or "Meet – Weekly sync".
                if t.hasPrefix("meet - ") || t.hasPrefix("meet – ") || t.contains("meet.google.com/") {
                    return "Google Meet (\(w.appName))"
                }
            default: break
            }
        }
        // A meeting app that is running while the microphone is live is almost certainly in a call.
        if s.micInUse, let id = s.runningBundleIDs.sorted().first(where: { meetingApps[$0] != nil }) {
            return meetingApps[id]
        }
        return nil
    }

    static let sharingMarkers = [
        "is sharing your screen", "is sharing a window", "is sharing a tab", "is sharing this tab",
        "share toolbar", "share statusbar", "you are screen sharing", "sharing control bar", "you're presenting",
        "you are presenting",
    ]

    static func detectSharing(_ s: RawContextSignals) -> String? {
        for w in s.windows where meetingApps[w.bundleID] != nil || browsers.contains(w.bundleID) {
            let t = w.title.lowercased()
            if let m = sharingMarkers.first(where: { t.contains($0) }) {
                return "\(meetingApps[w.bundleID] ?? w.appName) window \"\(m)\""
            }
        }
        return nil
    }

    static func detectPresenting(_ s: RawContextSignals, mirrored: Bool, external: Int,
                                 externalMeansPresenting: Bool) -> String? {
        if mirrored { return "display mirroring is on" }
        for w in titles(s, [powerpoint]) {
            let t = w.title.lowercased()
            if t.hasPrefix("powerpoint slide show") || t.contains("presenter view") { return "PowerPoint slide show" }
        }
        if s.frontmostBundleID == keynote, s.frontmostWindowCoversScreen { return "Keynote is playing" }
        if s.frontmostBundleID == powerpoint, s.frontmostWindowCoversScreen { return "PowerPoint is full screen" }
        if externalMeansPresenting, external > 0 { return "external display connected" }
        return nil
    }
}
