import AppKit
import AthaCore
import CoreGraphics
import Foundation

/// Samples on-device activity every 2 seconds and feeds the FocusEngine. Nothing here makes a network call;
/// the only network use is the optional domain labeling through the user's chosen provider.
/// Stops while the screen is asleep or locked.
@MainActor
final class ActivitySampler {
    struct TimelinePoint: Identifiable {
        let sample: ActivitySample
        let estimate: FocusEstimate
        var id: Date { sample.time }
    }

    static let interval: TimeInterval = 2
    /// Two hours of history for the Signals window, in memory only.
    static let timelineCapacity = 3600

    private(set) var estimate = FocusEstimate.initial()
    /// Latest meeting/presenting/sharing context from the same sample.
    private(set) var lastContext = ContextSnapshot()
    private(set) var lastSample: ActivitySample?
    private(set) var timeline: [TimelinePoint] = []
    var onUpdate: ((FocusEstimate) -> Void)?

    let engine = FocusEngine()
    let browser = BrowserProbe()
    let calendar = CalendarProbe()
    let macFocus = MacFocusProbe()
    private let labeler: DomainLabeler
    private let settings: () -> AppSettings
    private let provider: () -> ClassifierProvider?
    private var timer: Timer?
    private var lastTab: (bundleID: String, reading: BrowserProbe.Reading, at: Date)?
    private var tabReadInFlight = false
    private var tick = 0
    private var asleep = false
    /// Watched apps' window titles, refreshed every `windowEvery` samples or when the frontmost app changes.
    private var cachedWindows: [RawContextSignals.Window] = []
    private var cachedRunning: Set<String> = []
    private var cachedCamera = false
    private var cachedMacFocus: Bool?
    private var lastFront: String?
    static let windowEvery = 3

    init(store: Store?, settings: @escaping () -> AppSettings, provider: @escaping () -> ClassifierProvider?) {
        labeler = DomainLabeler(store: store)
        self.settings = settings
        self.provider = provider
        let ws = NSWorkspace.shared.notificationCenter
        for (name, sleeping) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.sessionDidResignActiveNotification, true),
                                 (NSWorkspace.screensDidWakeNotification, false), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setAsleep(sleeping) }
            }
        }
        // Re-read the tab as soon as the frontmost app changes.
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lastTab = nil; self?.requestTabRead() }
        }
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        t.tolerance = 0.5 // lets macOS coalesce wakeups
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sample()
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// Developer mode: replace the in-memory timeline (synthetic data for screenshots).
    func debugSetTimeline(_ points: [TimelinePoint]) { timeline = points }

    private func setAsleep(_ sleeping: Bool) {
        guard sleeping != asleep else { return }
        asleep = sleeping
        AthaLog.shared.debug("sampler: \(sleeping ? "paused (screen asleep or locked)" : "resumed")")
        if sleeping { stop() } else { start() }
    }

    // MARK: sampling

    private func sample() {
        tick += 1
        let s = settings()
        let now = Date()
        // System probes off the main thread (AX calls into other apps can be slow).
        let externalMeansPresenting = s.externalDisplayMeansPresenting
        let calendar = self.calendar, macFocus = self.macFocus
        let useCalendar = s.activity.calendar
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let refreshWindows = tick % Self.windowEvery == 1 || front != lastFront
        lastFront = front
        let cached = cachedWindows, cachedRunning = self.cachedRunning, cachedCamera = self.cachedCamera
        let cachedMacFocus = self.cachedMacFocus
        Task {
            let (ctx, front, covers, cal, focusOn, camera) = await Task.detached { () -> (ContextSnapshot, RawContextSignals, Bool, (meeting: Bool, focusBlock: Bool), Bool?, Bool) in
                var raw = ContextDetector.gatherSignals(includeWindows: refreshWindows)
                if !refreshWindows { raw.windows = cached; raw.runningBundleIDs = cachedRunning }
                let ctx = ContextEvaluator.evaluate(raw, externalDisplayMeansPresenting: externalMeansPresenting)
                return (ctx, raw, raw.frontmostWindowCoversScreen,
                        useCalendar ? calendar.snapshot(now: now) : (false, false),
                        refreshWindows ? macFocus.isFocused() : cachedMacFocus, refreshWindows || raw.micInUse ? ContextDetector.cameraInUse() : cachedCamera)
            }.value
            self.finishSample(at: now, settings: s, ctx: ctx, raw: front, covers: covers, cal: cal, macFocusOn: focusOn, camera: camera)
        }
    }

    private func finishSample(at now: Date, settings s: AppSettings, ctx: ContextSnapshot, raw: RawContextSignals, covers: Bool,
                              cal: (meeting: Bool, focusBlock: Bool), macFocusOn: Bool?, camera: Bool) {
        let bundle = raw.frontmostBundleID
        // Input rhythm from event timestamps only: never which keys.
        let since: (CGEventType) -> Double = { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }
        let window = Self.interval + 0.5
        let anyInput = since(CGEventType(rawValue: ~0)!)

        // Browser tab (domain + category only).
        var tabDomain: String?
        var tabCategory: ActivityCategory?
        var privateWindow = false
        if let bundle, BrowserProbe.supported[bundle] != nil, s.activity.browserTabs {
            if tick % 2 == 0 || lastTab?.bundleID != bundle { requestTabRead() }
            if let t = lastTab, t.bundleID == bundle, now.timeIntervalSince(t.at) < 10 {
                privateWindow = t.reading.isPrivate
                if let d = t.reading.domain {
                    tabDomain = d
                    tabCategory = Categorizer.listedCategory(d, s.activity) ?? labeler.cached(d)
                    if tabCategory == nil {
                        if s.activity.labelUnknownDomains {
                            labeler.labelIfNeeded(domain: d, title: t.reading.title, provider: provider())
                        }
                        tabCategory = .neutral
                    }
                }
            }
        }

        let appCategory = Categorizer.appCategory(bundle, s.activity)
        // Fullscreen video: a video app filling the screen, or a video site filling the screen while you are
        // just watching (no input for a while). A full-screen browser on the YouTube homepage is not "video".
        let videoSite = tabDomain.map { d in Self.videoDomains.contains { Categorizer.matches(d, $0) } } ?? false
        let video = covers && (Self.videoApps.contains(bundle ?? "") || (videoSite && anyInput >= Self.watchingAfter))
        let sample = ActivitySample(
            time: now, frontmostBundleID: bundle, frontmostName: raw.frontmostAppName, appCategory: appCategory,
            tabDomain: privateWindow ? nil : tabDomain, tabCategory: privateWindow ? nil : tabCategory, privateWindow: privateWindow,
            secondsSinceInput: anyInput, typed: since(.keyDown) < window, scrolled: since(.scrollWheel) < window,
            clicked: since(.leftMouseDown) < window || since(.rightMouseDown) < window,
            meeting: ctx.meetingApp, presenting: ctx.presentingReason, screenSharing: ctx.screenSharingReason,
            micInUse: raw.micInUse, cameraInUse: camera, calendarMeeting: cal.meeting, calendarFocusBlock: cal.focusBlock,
            macFocusOn: macFocusOn, fullscreenVideo: video)
        lastContext = ctx
        lastSample = sample
        cachedWindows = raw.windows
        cachedRunning = raw.runningBundleIDs
        cachedCamera = camera
        cachedMacFocus = macFocusOn
        let previousState = estimate.state
        estimate = engine.ingest(sample, override: s.focusOverride)
        timeline.append(TimelinePoint(sample: sample, estimate: estimate))
        if timeline.count > Self.timelineCapacity { timeline.removeFirst(timeline.count - Self.timelineCapacity) }
        if estimate.state != previousState {
            AthaLog.shared.debug(String(format: "focus: %@ -> %@ (score %.2f)", previousState.rawValue, estimate.state.rawValue, estimate.score))
        }
        onUpdate?(estimate)
    }

    private func requestTabRead() {
        guard !tabReadInFlight, let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              BrowserProbe.supported[bundle] != nil, settings().activity.browserTabs else { return }
        tabReadInFlight = true
        browser.read(bundle) { [weak self] reading in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.tabReadInFlight = false
                    self?.lastTab = (bundle, reading, Date())
                }
            }
        }
    }

    static let watchingAfter: Double = 20
    static let videoApps: Set<String> = ["com.apple.QuickTimePlayerX", "com.apple.TV", "com.colliderli.iina", "org.videolan.vlc", "com.netflix.Netflix"]
    static let videoDomains = ["youtube.com", "netflix.com", "twitch.tv", "vimeo.com", "disneyplus.com", "hulu.com", "primevideo.com", "max.com"]
}
