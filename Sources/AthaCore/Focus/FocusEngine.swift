import Foundation

/// Turns a stream of ActivitySamples into a FocusEstimate: candidate state from the latest signals,
/// a score from FocusScoring smoothed with an EMA, and hysteresis so states do not flap.
/// Pure and deterministic: time comes from the samples.
public final class FocusEngine {
    public private(set) var estimate: FocusEstimate
    private var window: [ActivitySample] = []
    private var lastTime: Date?
    // Dwell (the ramp): how long the current kind of activity has lasted, tolerating short excursions.
    private var dwellCategory: ActivityCategory?
    private var dwellStart: Date?
    private var excursion: (category: ActivityCategory, since: Date)?
    // Hysteresis.
    private var pending: (state: FocusState, since: Date)?

    public init(start: Date = Date()) { estimate = .initial(start) }

    @discardableResult
    public func ingest(_ s: ActivitySample, override: FocusOverride? = nil) -> FocusEstimate {
        let t = s.time
        let dt = lastTime.map { t.timeIntervalSince($0) } ?? 0
        lastTime = t
        window.append(s)
        window.removeAll { t.timeIntervalSince($0.time) > FocusScoring.switchWindow }

        let activeOverride = override?.isActive(at: t) == true ? override : nil
        let idle = s.secondsSinceInput >= FocusScoring.idleAfter && s.meetingSignal == nil
        updateDwell(category: s.effectiveCategory, at: t, idle: idle)

        // Candidate state.
        var signals: [FocusSignal] = []
        let candidate: FocusState
        if let o = activeOverride {
            candidate = o.kind == .focus ? .deepFocus : .leisure
            signals.append(FocusSignal(name: "Override", value: "\(o.kind == .focus ? "Focus" : "I'm free") until \(Self.clock(o.until))", effect: nil))
        } else if let m = s.meetingSignal {
            candidate = .meetingOrPresenting
            signals.append(FocusSignal(name: "Meeting", value: m, effect: nil))
        } else if idle {
            candidate = .idle
            signals.append(FocusSignal(name: "Idle", value: "no input for \(Int(s.secondsSinceInput / 60)) min", effect: nil))
        } else {
            candidate = Self.state(for: s.effectiveCategory)
        }
        signals.append(FocusSignal(name: "Frontmost", value: "\(s.frontmostName ?? s.frontmostBundleID ?? "?") (\(s.appCategory.rawValue))", effect: nil))
        if s.privateWindow {
            signals.append(FocusSignal(name: "Tab", value: "private window (ignored)", effect: nil))
        } else if let d = s.tabDomain {
            signals.append(FocusSignal(name: "Tab", value: "\(d) (\(s.tabCategory?.rawValue ?? "unlabeled"))", effect: nil))
        }
        signals.append(FocusSignal(name: "Last input", value: "\(Int(s.secondsSinceInput))s ago", effect: nil))
        if s.micInUse || s.cameraInUse {
            signals.append(FocusSignal(name: "Mic / camera", value: "\(s.micInUse ? "mic" : "")\(s.micInUse && s.cameraInUse ? " + " : "")\(s.cameraInUse ? "camera" : "")", effect: nil))
        }

        // Raw score.
        let raw: Double
        var features: FocusScoring.Features?
        if let o = activeOverride {
            raw = o.kind == .focus ? 1 : 0
        } else if s.meetingSignal != nil {
            raw = 1
        } else if idle {
            raw = 0
        } else {
            let f = FocusScoring.Features(
                category: s.effectiveCategory, dwellSeconds: dwellSeconds(for: s.effectiveCategory, at: t),
                typingRatio: ratio { $0.typed }, scrollOnlyRatio: ratio { $0.scrolled && !$0.typed },
                switchesPerMinute: switchesPerMinute(at: t), focusBlock: s.calendarFocusBlock, macFocusOn: s.macFocusOn == true)
            let (r, contributions) = FocusScoring.raw(f)
            raw = r
            features = f
            signals += contributions
        }

        // Smoothed score: overrides are explicit, and the first sample has nothing to smooth against.
        let firstSample = window.count == 1 && dt == 0
        let score = activeOverride != nil || firstSample
            ? raw : FocusScoring.smooth(previous: estimate.score, raw: raw, dt: dt)

        // Hysteresis: overrides and the very first sample commit immediately; everything else must hold.
        var state = estimate.state
        var since = estimate.stateSince
        if candidate == state {
            pending = nil
        } else if activeOverride != nil || firstSample {
            state = candidate; since = t; pending = nil
        } else {
            if pending?.state != candidate { pending = (candidate, t) }
            if let p = pending, t.timeIntervalSince(p.since) >= FocusScoring.hysteresisSeconds {
                state = candidate; since = p.since; pending = nil
            }
        }
        if let p = pending {
            signals.append(FocusSignal(name: "Changing to", value: "\(p.state.label) in \(Int(max(0, FocusScoring.hysteresisSeconds - t.timeIntervalSince(p.since))))s if it holds", effect: nil))
        }

        estimate = FocusEstimate(state: state, score: score, raw: raw, candidate: candidate, stateSince: since,
                                 override: activeOverride, signals: signals, time: t, features: features)
        return estimate
    }

    public static func state(for c: ActivityCategory) -> FocusState {
        switch c {
        case .focus: return .deepFocus
        case .communicating: return .communicating
        case .leisure: return .leisure
        case .neutral: return .neutral
        }
    }

    // MARK: features

    private func ratio(_ pred: (ActivitySample) -> Bool) -> Double {
        guard let last = window.last else { return 0 }
        let recent = window.filter { last.time.timeIntervalSince($0.time) <= FocusScoring.inputWindow }
        guard !recent.isEmpty else { return 0 }
        return Double(recent.filter(pred).count) / Double(recent.count)
    }

    private func switchesPerMinute(at t: Date) -> Double {
        guard window.count > 1 else { return 0 }
        var switches = 0
        for (a, b) in zip(window, window.dropFirst()) where a.activityKey != b.activityKey { switches += 1 }
        let span = max(60, t.timeIntervalSince(window[0].time))
        return Double(switches) / (span / 60)
    }

    private func updateDwell(category c: ActivityCategory, at t: Date, idle: Bool) {
        if idle { dwellCategory = nil; dwellStart = nil; excursion = nil; return }
        guard let current = dwellCategory, dwellStart != nil else {
            dwellCategory = c; dwellStart = t; excursion = nil; return
        }
        if c == current { excursion = nil; return }
        if excursion?.category != c { excursion = (c, t) }
        if let e = excursion, t.timeIntervalSince(e.since) >= FocusScoring.excursionGrace {
            dwellCategory = c; dwellStart = e.since; excursion = nil
        }
    }

    private func dwellSeconds(for c: ActivityCategory, at t: Date) -> Double {
        guard c == dwellCategory, let start = dwellStart else { return 0 }
        return t.timeIntervalSince(start)
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
    }
}
