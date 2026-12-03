import Foundation

/// What the user is doing right now.
public enum FocusState: String, Codable, CaseIterable, Sendable {
    case deepFocus = "DEEP_FOCUS"
    case meetingOrPresenting = "MEETING_OR_PRESENTING"
    case communicating = "COMMUNICATING"
    case leisure = "LEISURE"
    case idle = "IDLE"
    /// Active, but in an app or site that is not categorized (Finder, an unknown site). Thresholds follow the score.
    case neutral = "NEUTRAL"

    public var label: String {
        switch self {
        case .deepFocus: return "Deep focus"
        case .meetingOrPresenting: return "Meeting"
        case .communicating: return "Communicating"
        case .leisure: return "Leisure"
        case .idle: return "Idle"
        case .neutral: return "Neutral"
        }
    }
}

/// Category of an app or a website.
public enum ActivityCategory: String, Codable, CaseIterable, Sendable {
    case focus, communicating, leisure, neutral
}

/// Manual override from the menu bar. Beats the estimate and expires on its own.
public struct FocusOverride: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case focus, free }
    public var kind: Kind
    public var until: Date
    public init(kind: Kind, until: Date) { self.kind = kind; self.until = until }
    public func isActive(at now: Date) -> Bool { until > now }
}

/// One reading of on-device signals, taken every couple of seconds by the app's sampler.
/// Deliberately has no URL, page title, window title or keystroke field: only a domain for
/// non-private tabs, categories, booleans and timings.
public struct ActivitySample: Codable, Equatable, Sendable {
    public var time: Date
    public var frontmostBundleID: String?
    public var frontmostName: String?
    public var appCategory: ActivityCategory
    /// Host of the active tab ("docs.google.com"), only when a supported browser is frontmost and the window is not private.
    public var tabDomain: String?
    public var tabCategory: ActivityCategory?
    /// The frontmost browser window is private/incognito; nothing about it is read or kept.
    public var privateWindow: Bool
    public var secondsSinceInput: Double
    /// Input activity since the previous sample (from event timestamps only, never key contents).
    public var typed: Bool
    public var scrolled: Bool
    public var clicked: Bool
    /// Meeting app in a call, screen sharing, presenting (from the context detector).
    public var meeting: String?
    public var presenting: String?
    public var screenSharing: String?
    public var micInUse: Bool
    public var cameraInUse: Bool
    public var calendarMeeting: Bool
    public var calendarFocusBlock: Bool
    /// nil when macOS Focus status is unavailable.
    public var macFocusOn: Bool?
    public var fullscreenVideo: Bool

    public init(time: Date, frontmostBundleID: String? = nil, frontmostName: String? = nil, appCategory: ActivityCategory = .neutral,
                tabDomain: String? = nil, tabCategory: ActivityCategory? = nil, privateWindow: Bool = false,
                secondsSinceInput: Double = 0, typed: Bool = false, scrolled: Bool = false, clicked: Bool = false,
                meeting: String? = nil, presenting: String? = nil, screenSharing: String? = nil,
                micInUse: Bool = false, cameraInUse: Bool = false, calendarMeeting: Bool = false,
                calendarFocusBlock: Bool = false, macFocusOn: Bool? = nil, fullscreenVideo: Bool = false) {
        self.time = time; self.frontmostBundleID = frontmostBundleID; self.frontmostName = frontmostName
        self.appCategory = appCategory
        self.tabDomain = tabDomain; self.tabCategory = tabCategory; self.privateWindow = privateWindow
        self.secondsSinceInput = secondsSinceInput; self.typed = typed; self.scrolled = scrolled; self.clicked = clicked
        self.meeting = meeting; self.presenting = presenting; self.screenSharing = screenSharing
        self.micInUse = micInUse; self.cameraInUse = cameraInUse; self.calendarMeeting = calendarMeeting
        self.calendarFocusBlock = calendarFocusBlock; self.macFocusOn = macFocusOn; self.fullscreenVideo = fullscreenVideo
    }

    /// The category that describes what is on screen: the tab when a categorized tab is frontmost, else the app.
    public var effectiveCategory: ActivityCategory { tabCategory ?? appCategory }

    /// Identity for switch counting: app plus domain.
    var activityKey: String { "\(frontmostBundleID ?? "-")|\(tabDomain ?? "")" }

    /// Strong "do not disturb" signals. Calendar alone is not enough: the event may be skipped.
    public var meetingSignal: String? {
        if let p = presenting { return "presenting: \(p)" }
        if let s = screenSharing { return "screen sharing: \(s)" }
        if let m = meeting { return "meeting: \(m)" }
        if calendarMeeting && (micInUse || cameraInUse) { return "calendar meeting with mic/camera on" }
        if cameraInUse && micInUse { return "camera and microphone in use" }
        if fullscreenVideo { return "fullscreen video" }
        return nil
    }
}

/// One line of the "why" popover.
public struct FocusSignal: Equatable, Sendable, Identifiable {
    public var name: String
    public var value: String
    /// Contribution to the raw score (signed), nil for signals that set the state instead.
    public var effect: Double?
    public var id: String { name }
}

/// The engine's current answer.
public struct FocusEstimate: Equatable, Sendable {
    public var state: FocusState
    /// Smoothed score, 0 (free) to 1 (deep focus).
    public var score: Double
    /// Instantaneous score before smoothing.
    public var raw: Double
    /// State the signals point to right now; becomes `state` once it has held for the hysteresis period.
    public var candidate: FocusState
    public var stateSince: Date
    public var override: FocusOverride?
    public var signals: [FocusSignal]
    public var time: Date
    /// Inputs to the formula (nil when an override, meeting or idle set the score directly). For the Signals window.
    public var features: FocusScoring.Features?

    public static func initial(_ now: Date = Date()) -> FocusEstimate {
        FocusEstimate(state: .neutral, score: 0.3, raw: 0.3, candidate: .neutral, stateSince: now, override: nil,
                      signals: [], time: now, features: nil)
    }
}
