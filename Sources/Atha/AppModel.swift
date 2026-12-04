import AppKit
import Carbon.HIToolbox
import ApplicationServices
import AthaCore
import SwiftUI
@preconcurrency import UserNotifications

/// What the menu bar shows. Kept separate from AppModel and only updated when the visible text or icon
/// changes: every status item redraw makes AppKit re-snapshot it, which was most of Atha's idle CPU.
@MainActor
final class MenuBarState: ObservableObject {
    @Published private(set) var icon = "bell"
    @Published private(set) var text = ""
    private var flashUntil = Date.distantPast
    func set(icon: String, text: String) {
        guard Date() >= flashUntil else { return }
        if icon != self.icon { self.icon = icon }
        if text != self.text { self.text = text }
    }
    /// Briefly replaces the menu bar text (confirmation for the "that was wrong" hotkey).
    func flash(icon: String, text: String, seconds: TimeInterval = 3) {
        flashUntil = .distantPast
        set(icon: icon, text: text)
        flashUntil = Date().addingTimeInterval(seconds)
    }
}

@MainActor
final class AppModel: ObservableObject {
    let menuBar = MenuBarState()
    private(set) lazy var setup = SetupChecker(model: self)
    @Published var settings: AppSettings {
        didSet { if settings != oldValue { settingsChanged(from: oldValue) } }
    }
    @Published private(set) var held: [StoredDecision] = []
    /// The last few decisions, for marking right/wrong straight from the menu bar panel.
    @Published private(set) var latest: [StoredDecision] = []
    /// Banners still known by id, so a wrongly shown one can be hidden after the fact.
    private var recentBanners: [(decisionID: Int64, candidate: BannerCandidate, at: Date)] = []
    @Published private(set) var recent: [StoredDecision] = []
    @Published private(set) var context: ContextSnapshot?
    @Published private(set) var axTrusted = AXIsProcessTrusted()
    @Published private(set) var screenRecordingGranted = ContextDetector.screenRecordingGranted
    @Published var pretendMeeting = false
    @Published var pretendPresenting = false
    @Published var digestVisible = false { didSet { if digestVisible { refreshDigestSummary() } } }

    @Published private(set) var focus = FocusEstimate.initial()
    @Published private(set) var health = HealthTracker()
    @Published private(set) var now = Date()
    @Published private(set) var reviewRows: [StoredDecision] = []
    /// Asks the always-present menu bar label to open a window (for code outside SwiftUI views).
    @Published var windowRequest: String?
    @Published private(set) var digestSummary: DigestSummary?
    /// Reviewed decisions, for few-shot examples and threshold suggestions.
    @Published private(set) var reviewed: [StoredDecision] = []
    @Published private(set) var suggestions: [ThresholdSuggestion] = []
    /// Band -> wrong-mark count when the user dismissed its suggestion; it returns only after more marks.
    private var dismissedSuggestions: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "dismissedSuggestions") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "dismissedSuggestions") }
    }
    private var digestSummaryKey = ""
    private let notificationDelegate = NotificationDelegate()
    private var lastDigestCheck = Date.distantPast
    var seenApps: [(app: String, count: Int)] { (try? store?.appCounts()) ?? [] }
    @Published var reviewFilter: DecisionFilter = .all { didSet { refreshReview() } }
    @Published var reviewVisible = false { didSet { if reviewVisible { refreshReview() } } }

    let store: Store?
    private let monitor = BannerMonitor()
    private var processor: BannerProcessor!
    private(set) var sampler: ActivitySampler!
    private let log = AthaLog.shared
    private var provider: ClassifierProvider?
    private var timers: [Timer] = []
    private var warmUpWork: DispatchWorkItem?
    static let settingsKey = "settings.v1"

    init() {
        LoginItem.enforceSingleInstance()
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let s = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = s
        } else {
            settings = AppSettings()
        }
        // Developer mode can point Atha at a separate demo database (used to render README screenshots
        // without any real notifications): defaults write com.atha.mac demoDatabasePath /path/demo.sqlite
        let demoPath = DevMode.isOn ? UserDefaults.standard.string(forKey: "demoDatabasePath") : nil
        let dbPath = demoPath ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Atha/atha.sqlite").path
        do { store = try Store(path: dbPath) } catch {
            store = nil
            log.debug("store: failed to open \(dbPath): \(error)")
        }
        log.debug("Atha starting: macOS \(ProcessInfo.processInfo.operatingSystemVersionString), provider=\(settings.provider.rawValue)")
        provider = Self.makeProvider(settings)
        purge()
        refresh()
        refreshLearning()
        scheduleWarmUp(delay: 0)

        sampler = ActivitySampler(store: store, settings: { [unowned self] in self.settings },
                                  provider: { [unowned self] in self.provider })
        sampler.onUpdate = { [weak self] estimate in
            guard let self else { return }
            if self.focus.state == .meetingOrPresenting, estimate.state != .meetingOrPresenting,
               self.settings.digest.afterMeetings {
                self.deliverDigest(.meetingEnd)
            }
            self.focus = estimate
            self.updateMenuBar()
            self.context = Self.merge(self.sampler.lastContext, estimate: estimate, sample: self.sampler.lastSample,
                                      pretend: (self.pretendMeeting, self.pretendPresenting))
        }
        sampler.start()
        // Re-check every permission on each launch; open onboarding on first run or when something is missing.
        Task {
            await setup.refresh()
            if setup.needsAttention {
                try? await Task.sleep(nanoseconds: 700_000_000)
                windowRequest = "onboarding"
            }
        }
        // A sleeping Mac lets the model unload; warm it again on wake so the first decision is fast.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleWarmUp(delay: 3) }
        }
        UNUserNotificationCenter.current().delegate = notificationDelegate
        notificationDelegate.onOpenDigest = { [weak self] in self?.windowRequest = "digest" }
        DebugHooks.install(model: self)

        processor = BannerProcessor(
            store: store,
            settings: { [unowned self] in self.settings },
            provider: { [unowned self] in self.provider },
            context: { [weak self] in
                guard let me = self else { return ContextSnapshot() }
                let (settings, pretend, estimate, sample) = await me.contextInputs()
                let fresh = await Task.detached { Self.currentContext(settings: settings, pretend: (false, false), logSignals: true) }.value
                return Self.merge(fresh, estimate: estimate, sample: sample, pretend: pretend)
            },
            dismiss: { [unowned self] c in self.monitor.dismiss(c) })
        processor.screenshot = { await ContextDetector.captureFrontmostWindow() }
        processor.examples = { [weak self] n, state in
            FeedbackExamples.select(for: n, state: state, from: self?.reviewed ?? [])
        }
        processor.remapSimulated = DevMode.isOn
        processor.onUnrecognized = { [weak self] in self?.health.recordUnrecognized() }
        processor.onDismissResult = { [weak self] ok in
            self?.health.recordDismiss(success: ok)
            if !ok { self?.log.debug("health: dismissal failed") }
        }
        monitor.onReadResult = { [weak self] ok in
            guard let self, (self.health.readFailingSince == nil) != ok else { return }
            self.health.recordRead(ok: ok)
            self.log.debug("health: Notification Center \(ok ? "readable again" : "unreadable")")
        }
        processor.onOutcome = { [weak self] o in
            self?.context = o.context
            self?.refresh()
        }
        if demoPath != nil {
            // Demo database (screenshots): never read or record real banners while it is active.
            log.debug("demo: running on a demo database; banner monitoring is off")
            demoMode = true
        }
        monitor.onBanner = { [weak self] c in
            guard let self else { return }
            FixtureCapture.captureLive(c)
            Task {
                if let o = await self.processor.process(c), let id = o.decisionID {
                    self.recentBanners.append((id, c, Date()))
                    if self.recentBanners.count > 20 { self.recentBanners.removeFirst(self.recentBanners.count - 20) }
                }
            }
        }
        if axTrusted && !demoMode {
            monitor.start()
        } else {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        // Permission changes are rare; checking every 10 s keeps idle wakeups down.
        timers.append(Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPermissions() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        })
        HotKeys.shared.register([
            .init(keyCode: UInt32(kVK_ANSI_P), modifiers: HotKeys.modifiers, display: HotKeys.pauseDisplay) { [weak self] in
                self?.togglePauseOneHour()
            },
            .init(keyCode: UInt32(kVK_ANSI_R), modifiers: HotKeys.modifiers, display: HotKeys.releaseDisplay) { [weak self] in
                self?.releaseAllHeld()
            },
            .init(keyCode: UInt32(kVK_ANSI_W), modifiers: HotKeys.modifiers, display: HotKeys.wrongDisplay) { [weak self] in
                self?.markLatestShownWrong()
            },
        ])
        timers.append(Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStats(); self?.purge() }
        })
        // Keep the local model resident (Ollama keep_alive is 1h) so decisions stay fast.
        timers.append(Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleWarmUp(delay: 0) }
        })
    }

    // MARK: pipeline

    /// Developer mode: freeze the focus display on a given estimate (for screenshots).
    func debugSetFocus(_ e: FocusEstimate) {
        sampler.stop()
        focus = e
        updateMenuBar()
    }

    func debugStopMonitor() { monitor.stop(); debugMonitorStopped = true }
    func debugStartMonitor() { debugMonitorStopped = false; monitor.start() }
    private var debugMonitorStopped = false
    private var demoMode = false

    func captureHistoryFixtures(completion: @escaping (Int) -> Void) {
        FixtureCapture.captureHistory(snapshot: { [weak self] in self?.monitor.snapshotWindows() ?? [] }, completion: completion)
    }

    private func contextInputs() -> (AppSettings, (meeting: Bool, presenting: Bool), FocusEstimate, ActivitySample?) {
        (settings, (pretendMeeting, pretendPresenting), focus, sampler.lastSample)
    }

    /// Fresh meeting/presenting context for this banner plus the focus engine's current estimate.
    /// Only categories and a non-private domain go in; never URLs or titles.
    nonisolated static func merge(_ base: ContextSnapshot, estimate: FocusEstimate, sample: ActivitySample?,
                                  pretend: (meeting: Bool, presenting: Bool)) -> ContextSnapshot {
        var c = base
        c.focusState = estimate.state
        c.focusScore = (estimate.score * 100).rounded() / 100
        c.appCategory = sample?.appCategory
        c.tabCategory = sample?.privateWindow == true ? nil : sample?.tabCategory
        c.tabDomain = sample?.privateWindow == true ? nil : sample?.tabDomain
        c.macFocusOn = sample?.macFocusOn
        if pretend.meeting {
            c.meetingApp = c.meetingApp ?? "Simulated meeting (Debug menu)"
            c.focusState = .meetingOrPresenting; c.overridden = true
        }
        if pretend.presenting, c.presentingReason == nil {
            c.presentingReason = "simulated presenting (Debug menu)"; c.overridden = true
        }
        return c
    }

    // MARK: focus overrides

    func setOverride(_ kind: FocusOverride.Kind, minutes: Int) {
        settings.focusOverride = FocusOverride(kind: kind, until: Date().addingTimeInterval(Double(minutes) * 60))
        log.debug("override: \(kind.rawValue) for \(minutes) min")
    }

    func clearOverride() {
        settings.focusOverride = nil
        log.debug("override: cleared")
    }

    var activeOverride: FocusOverride? {
        guard let o = settings.focusOverride, o.isActive(at: now) else { return nil }
        return o
    }

    nonisolated static func currentContext(settings: AppSettings, pretend: (meeting: Bool, presenting: Bool),
                                           logSignals: Bool = false) -> ContextSnapshot {
        let t0 = Date()
        let signals = ContextDetector.gatherSignals()
        if logSignals {
            // Bundle ids and counts only: window titles can be page titles and are never logged.
            AthaLog.shared.debug("context: \(Int(Date().timeIntervalSince(t0) * 1000))ms front=\(signals.frontmostBundleID ?? "-") covers=\(signals.frontmostWindowCoversScreen) mic=\(signals.micInUse) displays=\(signals.displays.map { "\($0.isBuiltin ? "builtin" : "external")\($0.inMirrorSet ? "+mirror" : "")" }) watched_windows=\(signals.windows.count)")
        }
        var ctx = ContextEvaluator.evaluate(signals,
                                            externalDisplayMeansPresenting: settings.externalDisplayMeansPresenting)
        if pretend.meeting, ctx.meetingApp == nil { ctx.meetingApp = "Simulated meeting (Debug menu)"; ctx.overridden = true }
        if pretend.presenting, ctx.presentingReason == nil { ctx.presentingReason = "simulated presenting (Debug menu)"; ctx.overridden = true }
        return ctx
    }

    func refreshContext() {
        context = Self.merge(sampler.lastContext, estimate: focus, sample: sampler.lastSample,
                             pretend: (pretendMeeting, pretendPresenting))
    }

    // MARK: digest

    func refresh() {
        guard let store else { return }
        held = (try? store.held()) ?? []
        latest = (try? store.recent(limit: 3)) ?? []
        updateMenuBar()
        recent = (try? store.recent(limit: 150)) ?? []
        if digestVisible { refreshDigestSummary() }
        if reviewVisible { refreshReview() }
    }

    func refreshReview() {
        reviewRows = (try? store?.decisions(reviewFilter, limit: 1000)) ?? []
    }

    func refreshLearning() {
        reviewed = (try? store?.reviewed()) ?? []
        let dismissed = dismissedSuggestions
        suggestions = ThresholdAdvisor.suggestions(from: reviewed, thresholds: settings.thresholds).filter { s in
            guard let atDismiss = dismissed[s.band.rawValue] else { return true }
            return s.wrongHolds + s.wrongShows >= atDismiss + 3
        }
    }

    /// Applies a suggested threshold. Only ever called from the user's click.
    func apply(_ s: ThresholdSuggestion) {
        settings.thresholds.set(s.band, s.suggested)
        log.debug("thresholds: user applied suggestion \(s.band.rawValue) \(s.current) -> \(s.suggested)")
        refreshLearning()
    }

    func dismiss(_ s: ThresholdSuggestion) {
        dismissedSuggestions[s.band.rawValue] = s.wrongHolds + s.wrongShows
        refreshLearning()
    }

    func examples(for d: StoredDecision) -> [StoredDecision] {
        (try? store?.decisions(ids: d.decision.exampleIDs)) ?? []
    }

    func markContext(_ d: StoredDecision) -> (state: AthaCore.FocusState?, score: Double?)? {
        try? store?.feedbackContext(decisionID: d.id)
    }

    /// Right/wrong marks for the Review window. Tapping the same mark again clears it.
    func mark(_ d: StoredDecision, right: Bool) { setFeedback(d, rating: right ? 1 : -1) }

    var digestGroups: [DigestGroup] { DigestBuilder.groups(held) }

    func release(_ d: StoredDecision) {
        try? store?.setStatus(notificationID: d.notification.id, .released)
        log.debug("release: \(d.notification.app) id=\(d.notification.id.uuidString.prefix(8))")
        let n = d.notification
        deliver(id: n.id.uuidString, title: n.title.isEmpty ? n.app : "\(n.app): \(n.title)", subtitle: n.subtitle, body: n.body)
        refresh()
    }

    func releaseGroup(_ g: DigestGroup) { releaseMany(g.items) }

    /// Menu item and ⌃⌥⌘R: let everything currently held through.
    func releaseAllHeld() {
        let all = (try? store?.held()) ?? held
        log.debug("release: all \(all.count) held")
        releaseMany(all)
    }

    /// Re-delivers up to 3 individually; more than that become one summary so you are not flooded.
    private func releaseMany(_ items: [StoredDecision]) {
        guard !items.isEmpty else { return }
        if items.count <= 3 { items.forEach(release); return }
        for d in items { try? store?.setStatus(notificationID: d.notification.id, .released) }
        let apps = Dictionary(grouping: items, by: \.notification.app).map { "\($0.key) (\($0.value.count))" }.sorted()
        deliver(id: UUID().uuidString, title: "Released \(items.count) held notifications",
                subtitle: "", body: apps.joined(separator: ", "))
        refresh()
    }

    private func deliver(id: String, title: String, subtitle: String, body: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else {
                AthaLog.shared.debug("release: notification permission not granted; marked released without re-delivery")
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.subtitle = subtitle
            content.body = body
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }

    // MARK: digest delivery

    private func checkDigestSchedule() {
        guard let store, let kind = settings.digest.due(now: now, lastDelivery: try? store.lastDigest()) else { return }
        // Not in the middle of a meeting; the meeting-end delivery or the next check will pick it up.
        if focus.state == .meetingOrPresenting { return }
        deliverDigest(kind)
    }

    /// Posts one notification summarizing what was held since the last delivery. Records the delivery even when
    /// there is nothing new, so each slot fires once.
    func deliverDigest(_ kind: DigestSchedule.Kind) {
        guard let store else { return }
        let since = (try? store.lastDigest()) ?? .distantPast
        let newCount = (try? store.heldCount(since: since)) ?? 0
        try? store.recordDigest(kind: kind, itemCount: newCount)
        guard newCount > 0 || kind == .manual else {
            log.debug("digest: \(kind.rawValue) due, nothing new held")
            return
        }
        let all = (try? store.held()) ?? []
        let fb = DigestSummarizer.fallback(all)
        let top = DigestBuilder.groups(all).prefix(3).map { "\($0.app) (\($0.thread))" }
        let title: String
        switch kind {
        case .morning: title = "Morning brief: \(all.count) held overnight"
        case .meetingEnd: title = "Meeting over: \(all.count) held"
        default: title = "Atha digest: \(all.count) held"
        }
        let body = "\(fb.needsDecision.count) may need a decision. " + top.joined(separator: ", ")
        log.debug("digest: delivered \(kind.rawValue) with \(all.count) held (\(newCount) new)")
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { AthaLog.shared.debug("digest: notification permission not granted"); return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.categoryIdentifier = "digest"
            center.add(UNNotificationRequest(identifier: "digest-\(UUID().uuidString)", content: content, trigger: nil))
        }
    }

    /// The three-bucket summary for the digest window; one model call per distinct set of held items.
    func refreshDigestSummary() {
        let items = held
        let key = items.map { $0.notification.id.uuidString }.joined(separator: ",")
        guard key != digestSummaryKey else { return }
        digestSummaryKey = key
        digestSummary = DigestSummarizer.fallback(items)
        let provider = self.provider
        Task {
            let s = await DigestSummarizer.summarize(items, provider: provider)
            if self.digestSummaryKey == key { self.digestSummary = s }
        }
    }

    /// Opens the original app for a held item and marks it handled.
    func openOriginal(_ d: StoredDecision) -> Bool {
        let ok = AppOpener.open(appNamed: d.notification.app) || AppOpener.open(appNamed: d.notification.sourceApp)
            || (d.notification.fromIPhone && AppOpener.openIPhoneMirroring())
        if ok {
            try? store?.setStatus(notificationID: d.notification.id, .opened)
            log.debug("digest: opened \(d.notification.app) for id=\(d.notification.id.uuidString.prefix(8))")
            refresh()
        }
        return ok
    }

    // MARK: pause

    var pausedUntil: Date? {
        guard let until = settings.pausedUntil, until > now else { return nil }
        return until
    }

    /// Menu item and ⌃⌥⌘P: pause for an hour, or resume if a timed pause is running.
    func togglePauseOneHour() {
        if pausedUntil != nil {
            settings.pausedUntil = nil
            log.debug("pause: resumed early")
        } else {
            settings.pausedUntil = Date().addingTimeInterval(3600)
            log.debug("pause: paused for 1 hour")
        }
        now = Date()
    }

    private func tick() {
        now = Date()
        updateMenuBar()
        if let until = settings.pausedUntil, until <= now {
            settings.pausedUntil = nil
            log.debug("pause: timed pause ended")
        }
        if now.timeIntervalSince(lastDigestCheck) >= 60 {
            lastDigestCheck = now
            checkDigestSchedule()
        }
        if let o = settings.focusOverride, !o.isActive(at: now) {
            settings.focusOverride = nil
            log.debug("override: expired")
        }
    }

    func setFeedback(_ d: StoredDecision, rating: Int) {
        let newValue = d.feedback == rating ? nil : rating // tap again to clear
        try? store?.setFeedback(decisionID: d.id, rating: newValue)
        log.debug("feedback: decision \(d.id) \(d.decision.action.rawValue) \(d.notification.app) -> \(newValue.map(String.init) ?? "cleared")")
        if newValue == -1, d.decision.action == .show { holdIfStillOnScreen(d) }
        refresh()
        refreshLearning()
    }

    /// A banner was shown but should have been held. In Active mode, if it is still on screen, close it and
    /// put it in the digest, which is what should have happened.
    private func holdIfStillOnScreen(_ d: StoredDecision) {
        guard settings.effectiveMode() == .active,
              let entry = recentBanners.last(where: { $0.decisionID == d.id }),
              Date().timeIntervalSince(entry.at) < 120 else { return }
        if monitor.dismiss(entry.candidate) {
            try? store?.setStatus(notificationID: d.notification.id, .held)
            log.debug("feedback: closed the wrongly shown banner and moved it to the digest (decision \(d.id))")
        }
    }

    /// ⌃⌥⌘W: "that last one was wrong". Marks the most recent shown notification (last 10 minutes) as wrong.
    func markLatestShownWrong() {
        let cutoff = Date().addingTimeInterval(-600)
        guard let d = ((try? store?.recent(limit: 20)) ?? nil)?.first(where: {
            $0.decision.action == .show && $0.decision.source != .paused && $0.notification.receivedAt > cutoff
        }) else {
            menuBar.flash(icon: "questionmark.circle", text: "Nothing to mark")
            return
        }
        if d.feedback != -1 { setFeedback(d, rating: -1) }
        menuBar.flash(icon: "xmark.circle.fill", text: "Marked wrong: \(d.notification.app)")
    }

    func refreshStats() {
        try? store?.refreshDailyStats(from: Date().addingTimeInterval(-2 * 86_400), to: Date().addingTimeInterval(60))
    }

    func weekStats(endingDaysAgo: Int = 0) -> [DailyStats] {
        refreshStats()
        let end = Calendar.current.date(byAdding: .day, value: -endingDaysAgo, to: Date())!
        return StatsBuilder.week(ending: end, from: (try? store?.dailyStats()) ?? [])
    }

    private func purge() {
        if let n = try? store?.purge(olderThanDays: max(1, settings.retentionDays)), n > 0 {
            log.debug("retention: purged \(n) notification(s) older than \(settings.retentionDays) days")
        }
    }

    // MARK: settings / providers

    private func settingsChanged(from old: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
        if old.provider != settings.provider || old.ollamaModel != settings.ollamaModel
            || old.ollamaURL != settings.ollamaURL || old.anthropicModel != settings.anthropicModel {
            provider = Self.makeProvider(settings)
            digestSummaryKey = ""
            scheduleWarmUp(delay: 1)
        }
        if old.retentionDays != settings.retentionDays { purge(); refresh() }
        if settings.screenshotsEnabled && !old.screenshotsEnabled && !ContextDetector.screenRecordingGranted {
            CGRequestScreenCaptureAccess()
        }
        if old.mode != settings.mode { log.debug("settings: mode=\(settings.mode.rawValue)") }
    }

    static func makeProvider(_ s: AppSettings) -> ClassifierProvider {
        switch s.provider {
        case .ollama: return OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        case .anthropic: return AnthropicProvider(model: s.anthropicModel, apiKey: { Keychain.anthropicKey() })
        }
    }

    private func scheduleWarmUp(delay: TimeInterval) {
        warmUpWork?.cancel()
        guard let ollama = provider as? OllamaProvider else { return }
        let work = DispatchWorkItem { Task { await ollama.warmUp(); AthaLog.shared.debug("ollama: warmed \(ollama.model)") } }
        warmUpWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Whether the configured classifier answers (for onboarding).
    func ollamaCheck() async -> (ok: Bool, detail: String) {
        if settings.provider == .anthropic {
            return Keychain.anthropicKey() == nil ? (false, "Anthropic selected but no API key") : (true, "Anthropic, \(settings.anthropicModel)")
        }
        guard let url = URL(string: settings.ollamaURL)?.appendingPathComponent("api/tags"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (false, "Ollama is not running at \(settings.ollamaURL) (brew services start ollama)")
        }
        let names = ((obj["models"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        let model = settings.ollamaModel
        let found = names.contains(model) || names.contains("\(model):latest")
        return found ? (true, "Ollama, \(model)") : (false, "Model \(model) not installed (ollama pull \(model))")
    }

    /// Runs one classification on a fixed sample with a neutral context, for the Settings "Test" button.
    func testClassifier() async -> String {
        var s = settings
        s.mode = .shadow; s.vipSenders = []; s.keywords = []
        let sample = NotificationItem(sourceApp: "Shopping", app: "Shopping", title: "", body: "Flash sale! 30% off sneakers ends tonight")
        let d = await DecisionPipeline(settings: s, provider: provider).decide(sample, context: ContextSnapshot(frontmostApp: "Xcode"))
        return "\(d.action.rawValue.uppercased()) (importance \(d.importance.map(String.init) ?? "-"), \(d.latencyMs) ms, \(d.source.rawValue)): \(d.reason)"
    }

    // MARK: permissions

    private func checkPermissions() {
        let trusted = AXIsProcessTrusted()
        if health.accessibilityGranted != trusted { health.accessibilityGranted = trusted }
        if trusted != axTrusted {
            axTrusted = trusted
            log.debug("permissions: Accessibility \(trusted ? "granted" : "revoked")")
        }
        if trusted && !monitor.isRunning && !debugMonitorStopped && !demoMode { monitor.start() }
        if !trusted && monitor.isRunning { monitor.stop() }
        // A TCC round trip; only worth it when screenshots are on.
        if settings.screenshotsEnabled { screenRecordingGranted = ContextDetector.screenRecordingGranted }
    }

    func openPrivacyPane(_ anchor: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }

    // MARK: menu bar presentation

    var statusLine: String {
        if !axTrusted { return "Needs Accessibility permission" }
        let mode = settings.effectiveMode()
        if mode == .paused { return "Paused: everything shows" }
        let prefix = mode == .shadow ? "Shadow (logging only, nothing hidden)" : "Active"
        switch context?.mode ?? .normal {
        case .normal: return prefix
        case .meeting: return "\(prefix) · meeting (\(context?.meetingApp ?? ""))"
        case .presenting: return "\(prefix) · presenting"
        }
    }

    var providerLine: String {
        settings.provider == .ollama ? "Local · \(settings.ollamaModel)" : "Anthropic · \(settings.anthropicModel)"
    }

    var healthIssues: [HealthIssue] { health.issues(now: now) }

    func acknowledgeIssue(_ issue: HealthIssue) {
        switch issue.kind {
        case .unknownFormat: health.clearUnrecognized()
        case .dismissFailing: health.recordDismiss(success: true)
        case .accessibility: openPrivacyPane("Privacy_Accessibility")
        case .notificationCenterUnreadable: break
        }
    }

    var modeExplanation: String {
        switch settings.effectiveMode() {
        case .shadow: return "Shadow: deciding and logging every banner, hiding nothing."
        case .active: return "Active: held banners are hidden and kept in the digest."
        case .paused: return pausedUntil != nil ? "Paused for now: everything shows." : "Paused: everything shows."
        }
    }

    func updateMenuBar() { menuBar.set(icon: menuIcon, text: menuBarText) }

    /// Short text next to the menu bar icon: state and score (one decimal, so it changes rarely).
    var menuBarText: String {
        let short: String
        switch focus.state {
        case .deepFocus: short = "Focus"
        case .meetingOrPresenting: short = "Meeting"
        case .communicating: short = "Chat"
        case .leisure: short = "Free"
        case .idle: short = "Idle"
        case .neutral: short = ""
        }
        let score = String(format: "%.1f", focus.score).replacingOccurrences(of: "0.", with: ".")
        let held = settings.effectiveMode() == .active && !held.isEmpty ? " · \(held.count)" : ""
        return (short.isEmpty ? score : "\(short) \(score)") + held
    }

    var stateIcon: String {
        switch focus.state {
        case .deepFocus: return "brain.head.profile"
        case .meetingOrPresenting: return "video.fill"
        case .communicating: return "bubble.left.and.bubble.right"
        case .leisure: return "cup.and.saucer"
        case .idle: return "moon.zzz"
        case .neutral: return "circle.dashed"
        }
    }

    var stateColor: Color {
        focus.score > settings.thresholds.highScoreAbove ? .purple : focus.score < settings.thresholds.lowScoreBelow ? .green : .blue
    }

    /// Tray family: Atha holds things for later. Outline = shadow (watching, hiding nothing),
    /// filled = active, full = active and holding something, arrow up = paused (letting everything through).
    var menuIcon: String {
        if !healthIssues.isEmpty { return "exclamationmark.triangle.fill" }
        switch settings.effectiveMode() {
        case .paused: return "tray.and.arrow.up"
        case .shadow: return "tray"
        case .active: return held.isEmpty ? "tray.fill" : "tray.full.fill"
        }
    }
}
