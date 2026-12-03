import Foundation

/// The focus-score formula, in one place. Every weight is explained; change them here only.
///
///   raw = category × (BASE + DEPTH × ramp)      what is on screen, deepening the longer you stay with it
///       + TYPING  × typingEngagement             active typing in a focus/neutral context
///       + BLOCK   × calendarFocusBlock           you scheduled focus time
///       + MACFOCUS × macOSFocusOn                you turned on a macOS Focus
///       − SWITCH  × switchPenalty                rapid app/tab switching
///       − SCROLL  × passiveScrolling             scrolling without typing in a leisure context
///   raw is clamped to 0...1, then smoothed with an exponential moving average.
///
/// With these numbers a steady coding session starts near 0.5, crosses 0.7 after about 5 minutes
/// and settles near 0.9 after 10. Feeds and video stay near 0.
public enum FocusScoring {
    // MARK: category

    /// How "focused" each kind of app or site is on its own.
    public static let categoryValue: [ActivityCategory: Double] = [
        .focus: 1.0,         // editors, terminals, papers, docs
        .neutral: 0.4,       // uncategorized: could be either
        .communicating: 0.25, // chat and mail are engaged but interruptible by nature
        .leisure: 0.0,       // video, feeds, shopping, games
    ]
    /// Share of the category value you get immediately on arrival.
    public static let base = 0.30
    /// Extra share earned by staying with the same kind of activity (the ramp).
    public static let depth = 0.40
    /// Time to earn the full depth: sustained focus builds over 10 minutes.
    public static let rampSeconds: Double = 600
    /// Brief excursions shorter than this (checking a chat) do not reset the ramp.
    public static let excursionGrace: Double = 20

    // MARK: input rhythm

    /// Typing raises the score by up to this much...
    public static let typingWeight = 0.20
    /// ...reaching the full amount when you typed in at least this share of samples over the last minute.
    public static let typingFullRatio = 0.5
    public static let inputWindow: Double = 60

    /// Scrolling without typing in a leisure context (feeds) lowers the score by up to this much.
    public static let passiveScrollWeight = 0.15

    // MARK: switching

    /// Rapid switching lowers the score by up to this much...
    public static let switchWeight = 0.30
    /// ...reaching the full penalty at this many app/tab switches per minute (over the last 3 minutes).
    public static let switchesForFullPenalty: Double = 6
    public static let switchWindow: Double = 180

    // MARK: schedule and system focus

    /// A calendar event that looks like focus time ("Focus", "Deep work", "Heads down").
    public static let focusBlockWeight = 0.10
    /// A macOS Focus is on.
    public static let macFocusWeight = 0.05

    // MARK: dynamics

    /// EMA time constant: the smoothed score moves about 63% of the way to the raw score in this many seconds.
    public static let emaTimeConstant: Double = 45
    /// A new state must hold this long before it replaces the current one (prevents flapping).
    public static let hysteresisSeconds: Double = 20
    /// No keyboard or mouse input for this long means IDLE (unless a meeting or fullscreen video is on).
    public static let idleAfter: Double = 180

    // MARK: formula

    public struct Features: Equatable, Sendable {
        public var category: ActivityCategory
        public var dwellSeconds: Double
        public var typingRatio: Double
        public var scrollOnlyRatio: Double
        public var switchesPerMinute: Double
        public var focusBlock: Bool
        public var macFocusOn: Bool
    }

    public static func raw(_ f: Features) -> (score: Double, contributions: [FocusSignal]) {
        let value = categoryValue[f.category] ?? 0.4
        let ramp = min(1, max(0, f.dwellSeconds / rampSeconds))
        let categoryPart = value * (base + depth * ramp)
        // Typing only counts as focus outside leisure (typing in a game or a comment box is not deep work).
        let typingPart = f.category == .leisure ? 0 : typingWeight * min(1, f.typingRatio / typingFullRatio)
        let blockPart = f.focusBlock ? focusBlockWeight : 0
        let macPart = f.macFocusOn ? macFocusWeight : 0
        let switchPart = -switchWeight * min(1, f.switchesPerMinute / switchesForFullPenalty)
        let scrollPart = f.category == .leisure ? -passiveScrollWeight * min(1, f.scrollOnlyRatio / 0.5) : 0
        let total = min(1, max(0, categoryPart + typingPart + blockPart + macPart + switchPart + scrollPart))
        let fmt = { (d: Double) in String(format: "%.0f%%", d * 100) }
        let contributions = [
            FocusSignal(name: "Category", value: f.category.rawValue, effect: value * base),
            FocusSignal(name: "Sustained", value: "\(Int(f.dwellSeconds / 60)) min (\(fmt(ramp)) of ramp)", effect: value * depth * ramp),
            FocusSignal(name: "Typing", value: "\(fmt(f.typingRatio)) of last minute", effect: typingPart),
            FocusSignal(name: "Switching", value: String(format: "%.1f/min", f.switchesPerMinute), effect: switchPart),
            FocusSignal(name: "Passive scrolling", value: fmt(f.scrollOnlyRatio), effect: scrollPart),
            FocusSignal(name: "Calendar focus block", value: f.focusBlock ? "yes" : "no", effect: blockPart),
            FocusSignal(name: "macOS Focus", value: f.macFocusOn ? "on" : "off", effect: macPart),
        ]
        return (total, contributions)
    }

    /// EMA step for samples `dt` seconds apart.
    public static func smooth(previous: Double, raw: Double, dt: Double) -> Double {
        guard dt > 0 else { return previous }
        let alpha = 1 - exp(-dt / emaTimeConstant)
        return previous + alpha * (raw - previous)
    }
}
