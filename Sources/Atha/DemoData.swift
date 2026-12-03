import AppKit
import AthaCore
import SwiftUI

/// Developer mode only: fictional data for README screenshots. Every name and message here is made up.
@MainActor
enum DemoData {
    private struct Rng { var s: UInt64; mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) } }

    static func seed(_ store: Store, now: Date = Date()) throws {
        let th = Thresholds()
        func add(_ app: String, _ title: String, _ subtitle: String = "", body: String, imp: Int?, source: DecisionSource = .classifier,
                 state: AthaCore.FocusState, score: Double, mode: OperatingMode, minutesAgo: Double, reason: String, mark: Int? = nil,
                 front: String = "Visual Studio Code", frontCat: ActivityCategory = .focus, related: Bool = false,
                 forceAction: Action? = nil, released: Bool = false, opened: Bool = false) throws {
            let (t, band) = th.threshold(state: state, score: score)
            let action = forceAction ?? (source == .rule ? .show : ((imp ?? 0) >= t ? .show : .hold))
            let at = now.addingTimeInterval(-minutesAgo * 60)
            let n = NotificationItem(receivedAt: at, sourceApp: app, app: app, title: title, subtitle: subtitle, body: body)
            var ctx = ContextSnapshot(frontmostApp: front)
            ctx.focusState = state; ctx.focusScore = score; ctx.appCategory = frontCat
            if state == .meetingOrPresenting { ctx.meetingApp = "Zoom" }
            let comparison = source == .classifier ? " (importance \(imp ?? 0)\(related ? " incl. +1 related" : "") \(action == .show ? "≥" : "<") \(t) in \(state.rawValue))" : ""
            let d = Decision(action: action, importance: imp, reason: reason + comparison, source: source, provider: source == .classifier ? "ollama" : nil,
                             model: source == .classifier ? "llama3.2:3b" : nil, latencyMs: source == .classifier ? 850 + Int(minutesAgo.truncatingRemainder(dividingBy: 300)) : 2,
                             focusState: state, focusScore: score, threshold: t, thresholdBand: band, related: related)
            let dismissed: Bool? = action == .hold && mode == .active ? true : nil
            let id = try store.record(n, decision: d, context: ctx, mode: mode, dismissed: dismissed,
                                      totalMs: d.latencyMs + 40, at: at)
            if let mark { try store.setFeedback(decisionID: id, rating: mark) }
            if released { try store.setStatus(notificationID: n.id, .released) }
            if opened && action == .hold && mode == .active && !released { try store.setStatus(notificationID: n.id, .opened) }
        }

        // Today, Active mode: what the digest shows.
        try add("Slack", "Priya Raman", body: "Can you review the onboarding PR before tomorrow's standup?", imp: 7, state: .deepFocus, score: 0.86, mode: .active, minutesAgo: 12,
                reason: "Direct request for a review, but it can wait until the next break")
        try add("Mail", "Landlord", "Plumber visit", body: "Could you confirm a time on Thursday morning?", imp: 6, state: .deepFocus, score: 0.84, mode: .active, minutesAgo: 25,
                reason: "Needs a reply this week, not right now")
        try add("GitHub", "CI", body: "All checks passed on feature/onboarding", imp: 4, state: .deepFocus, score: 0.81, mode: .active, minutesAgo: 31,
                reason: "Routine success notice")
        try add("Slack", "#design", body: "Updated mocks for the settings screen are up", imp: 4, state: .deepFocus, score: 0.79, mode: .active, minutesAgo: 44,
                reason: "Channel update, no action needed")
        try add("Mail", "The Weekly Brief", "Issue 112", body: "Five stories you missed this week", imp: 2, state: .deepFocus, score: 0.77, mode: .active, minutesAgo: 52,
                reason: "Newsletter")
        try add("Shopping", "", body: "Flash sale: 40% off everything, tonight only", imp: 1, state: .deepFocus, score: 0.74, mode: .active, minutesAgo: 58,
                reason: "Promotion")
        try add("Instagram", "", body: "alex.m and 12 others liked your photo", imp: 1, state: .communicating, score: 0.32, mode: .active, minutesAgo: 75,
                reason: "Social like", front: "Messages", frontCat: .communicating)
        try add("Slack", "Dana Lee", body: "Prod checkout is failing, can you jump on a call?", imp: 9, state: .deepFocus, score: 0.88, mode: .active, minutesAgo: 8,
                reason: "Someone is blocked on you right now")
        try add("GitHub", "CI", body: "Build failed on main: 3 tests failing in AuthTests", imp: 7, state: .deepFocus, score: 0.83, mode: .active, minutesAgo: 18,
                reason: "Failure in the code being edited", related: true)
        try add("Messages", "Bank", body: "Your verification code is 482913", imp: 10, source: .rule, state: .deepFocus, score: 0.8, mode: .active, minutesAgo: 35,
                reason: "Protected: security or verification code")
        try add("Calendar", "Design review", body: "3:00 – 3:30 PM", imp: 10, source: .rule, state: .deepFocus, score: 0.82, mode: .active, minutesAgo: 40,
                reason: "Protected: calendar event starting soon")
        try add("Messages", "Mom", body: "Call me when you have a minute, no rush", imp: 5, state: .leisure, score: 0.05, mode: .active, minutesAgo: 95,
                reason: "Personal message, fine to see while browsing", front: "Google Chrome", frontCat: .neutral)

        // The calibration week in Shadow mode, with right/wrong marks.
        let templates: [(String, String, String, Int)] = [
            ("Slack", "Sam Ortiz", "Quick question about the API rate limits", 7),
            ("Slack", "#random", "Lunch is in the kitchen", 3),
            ("Mail", "Product Updates", "What's new this month", 2),
            ("GitHub", "Dependabot", "Bumped 3 dependencies", 3),
            ("Linear", "Ana Silva", "Assigned you: Fix flaky login test", 6),
            ("Messages", "Jordan", "Are you free this weekend?", 5),
            ("Shopping", "", "Your cart is waiting, 10% off today", 1),
            ("Mail", "Recruiter", "Exciting opportunity at a fast-growing startup", 2),
            ("Slack", "Priya Raman", "Thanks for the fix yesterday!", 4),
            ("Calendar", "Invitation", "Dana invited you to Planning on Friday", 4),
        ]
        var rng = Rng(s: 42)
        for day in 1...6 {
            let mode: OperatingMode = day >= 3 ? .shadow : .active
            for k in 0..<(7 + day % 3) {
                let t = templates[(day * 3 + k) % templates.count]
                let deep = rng.next() < 0.6
                let state: AthaCore.FocusState = deep ? .deepFocus : [.communicating, .leisure, .neutral][Int(rng.next() * 3)]
                let score = deep ? 0.72 + rng.next() * 0.2 : 0.1 + rng.next() * 0.5
                let action: Action = t.3 >= th.threshold(state: state, score: score).value ? .show : .hold
                // A recurring pattern for the advisor to notice: deep-focus holds of direct requests marked wrong.
                let mark: Int? = rng.next() < 0.75 ? ((deep && action == .hold && t.3 >= 6) ? -1 : (rng.next() < 0.9 ? 1 : -1)) : nil
                try add(t.0, t.1, body: t.2, imp: t.3, state: state, score: score, mode: mode,
                        minutesAgo: Double(day) * 1440 + Double(k) * 47 + 30, reason: t.3 >= 6 ? "Direct request" : "Low urgency",
                        mark: mark, front: deep ? "Visual Studio Code" : "Slack", frontCat: deep ? .focus : .communicating,
                        released: mode == .active && action == .hold && k == 0, opened: true)
            }
        }
        // Make sure the threshold advisor has enough for a suggestion.
        for k in 0..<4 {
            try add("Slack", "Sam Ortiz", body: "Can you take a look at my question when you get a sec?", imp: 7, state: .deepFocus, score: 0.8 + Double(k) * 0.03,
                    mode: .shadow, minutesAgo: Double(2 + k) * 1440 + 400, reason: "Direct question", mark: -1)
        }
        try store.refreshDailyStats(from: now.addingTimeInterval(-8 * 86_400), to: now.addingTimeInterval(60))
    }

    /// A 40-minute synthetic morning: chat, a call, a video break, tab hopping, then a long coding stretch.
    static func timeline(now: Date = Date()) -> (points: [ActivitySampler.TimelinePoint], final: FocusEstimate) {
        let start = now.addingTimeInterval(-40 * 60)
        let engine = FocusEngine(start: start)
        var points: [ActivitySampler.TimelinePoint] = []
        var last = FocusEstimate.initial(start)
        var i = 0
        var t = 0.0
        while t < 40 * 60 {
            let time = start.addingTimeInterval(t)
            let minute = t / 60
            var s: ActivitySample
            switch minute {
            case ..<5:
                s = ActivitySample(time: time, frontmostBundleID: "com.tinyspeck.slackmacgap", frontmostName: "Slack", appCategory: .communicating,
                                   secondsSinceInput: 1, typed: i % 3 == 0, clicked: i % 4 == 0)
            case ..<10:
                s = ActivitySample(time: time, frontmostBundleID: "us.zoom.xos", frontmostName: "zoom.us", appCategory: .neutral,
                                   secondsSinceInput: 20, meeting: "Zoom", micInUse: true, cameraInUse: true)
            case ..<13:
                s = ActivitySample(time: time, frontmostBundleID: "com.google.Chrome", frontmostName: "Google Chrome", appCategory: .neutral,
                                   tabDomain: "youtube.com", tabCategory: .leisure, secondsSinceInput: 2, scrolled: true)
            case ..<15:
                let hop = [("github.com", ActivityCategory.focus), ("x.com", .leisure), ("docs.google.com", .focus), ("reddit.com", .leisure)][(i / 3) % 4]
                s = ActivitySample(time: time, frontmostBundleID: "com.google.Chrome", frontmostName: "Google Chrome", appCategory: .neutral,
                                   tabDomain: hop.0, tabCategory: hop.1, secondsSinceInput: 1, typed: i % 5 == 0, scrolled: true)
            default:
                s = ActivitySample(time: time, frontmostBundleID: "com.microsoft.VSCode", frontmostName: "Visual Studio Code", appCategory: .focus,
                                   secondsSinceInput: 1, typed: i % 10 < 7, scrolled: i % 10 == 8)
            }
            last = engine.ingest(s)
            points.append(.init(sample: s, estimate: last))
            i += 1; t += 2
        }
        return (points, last)
    }
}

/// Renders Atha's own SwiftUI views offscreen into PNGs (no Screen Recording permission needed).
@MainActor
enum ScreenshotRenderer {
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Atha/Screenshots")
    }

    struct Job { let name: String; let size: CGSize?; let width: CGFloat; let delay: TimeInterval; let view: AnyView }

    static func run(_ jobs: [Job], completion: @escaping ([String]) -> Void) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var done: [String] = []
        func next(_ rest: ArraySlice<Job>) {
            guard let job = rest.first else { completion(done); return }
            // Offscreen renders have no window background: paint one so dark-mode text stays readable.
            let host = NSHostingView(rootView: job.view
                .background(Color(nsColor: NSColor(calibratedWhite: 0.14, alpha: 1)))
                .environment(\.colorScheme, .dark))
            host.appearance = NSAppearance(named: .darkAqua)
            let initial = job.size ?? CGSize(width: job.width, height: 400)
            let win = NSWindow(contentRect: NSRect(x: -12000, y: -12000, width: initial.width, height: initial.height),
                               styleMask: [.borderless], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: .darkAqua)
            win.backgroundColor = NSColor.windowBackgroundColor
            win.contentView = host
            win.orderFrontRegardless()
            if job.size == nil {
                host.layoutSubtreeIfNeeded()
                let fit = host.fittingSize
                win.setContentSize(CGSize(width: job.width, height: fit.height))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + job.delay) {
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try? png.write(to: directory.appendingPathComponent("\(job.name).png"))
                        done.append(job.name)
                    }
                }
                win.orderOut(nil)
                next(rest.dropFirst())
            }
        }
        next(jobs[...])
    }
}
