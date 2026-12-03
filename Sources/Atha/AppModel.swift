import AppKit
import Carbon.HIToolbox
import ApplicationServices
import AthaCore
import SwiftUI
@preconcurrency import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings {
        didSet { if settings != oldValue { settingsChanged(from: oldValue) } }
    }
    @Published private(set) var held: [StoredDecision] = []
    @Published private(set) var recent: [StoredDecision] = []
    @Published private(set) var summaries: [String: String] = [:]
    @Published private(set) var context: ContextSnapshot?
    @Published private(set) var axTrusted = AXIsProcessTrusted()
    @Published private(set) var screenRecordingGranted = ContextDetector.screenRecordingGranted
    @Published var pretendMeeting = false
    @Published var pretendPresenting = false
    @Published var digestVisible = false { didSet { if digestVisible { refreshSummaries() } } }

    @Published private(set) var focus = FocusEstimate.initial()
    @Published private(set) var health = HealthTracker()
    @Published private(set) var now = Date()
    @Published private(set) var reviewRows: [StoredDecision] = []
    var seenApps: [(app: String, count: Int)] { (try? store?.appCounts()) ?? [] }
    @Published var reviewFilter: DecisionFilter = .all { didSet { refreshReview() } }
    @Published var reviewVisible = false { didSet { if reviewVisible { refreshReview() } } }

    let store: Store?
    private let monitor = BannerMonitor()
    private var processor: BannerProcessor!
    private(set) var sampler: ActivitySampler!
    private let log = AthaLog.shared
    private var provider: ClassifierProvider?
    private var summaryKeys: [String: String] = [:]
    private var timers: [Timer] = []
    private var warmUpWork: DispatchWorkItem?
    static let settingsKey = "settings.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let s = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = s
        } else {
            settings = AppSettings()
        }
        let dbPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Atha/atha.sqlite").path
        do { store = try Store(path: dbPath) } catch {
            store = nil
            log.debug("store: failed to open \(dbPath): \(error)")
        }
        log.debug("Atha starting: macOS \(ProcessInfo.processInfo.operatingSystemVersionString), provider=\(settings.provider.rawValue)")
        provider = Self.makeProvider(settings)
        purge()
        refresh()
        scheduleWarmUp(delay: 0)

        sampler = ActivitySampler(store: store, settings: { [unowned self] in self.settings },
                                  provider: { [unowned self] in self.provider })
        sampler.onUpdate = { [weak self] estimate in
            guard let self else { return }
            self.focus = estimate
            self.context = Self.merge(self.sampler.lastContext, estimate: estimate, sample: self.sampler.lastSample,
                                      pretend: (self.pretendMeeting, self.pretendPresenting))
        }
        sampler.start()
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
        monitor.onBanner = { [weak self] c in
            guard let self else { return }
            FixtureCapture.captureLive(c)
            Task { await self.processor.process(c) }
        }
        if axTrusted {
            monitor.start()
        } else {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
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
        ])
        timers.append(Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.purge() }
        })
        // Keep the local model resident (Ollama keep_alive is 1h) so decisions stay fast.
        timers.append(Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleWarmUp(delay: 0) }
        })
    }

    // MARK: pipeline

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
        recent = (try? store.recent(limit: 150)) ?? []
        if digestVisible { refreshSummaries() }
        if reviewVisible { refreshReview() }
    }

    func refreshReview() {
        reviewRows = (try? store?.decisions(reviewFilter, limit: 1000)) ?? []
    }

    /// Right/wrong marks for the Review window. Tapping the same mark again clears it.
    func mark(_ d: StoredDecision, right: Bool) { setFeedback(d, rating: right ? 1 : -1) }

    var heldGroups: [(app: String, items: [StoredDecision])] {
        Dictionary(grouping: held, by: { $0.notification.app })
            .map { (app: $0.key, items: $0.value.sorted { $0.notification.receivedAt > $1.notification.receivedAt }) }
            .sorted { ($0.items.first?.notification.receivedAt ?? .distantPast) > ($1.items.first?.notification.receivedAt ?? .distantPast) }
    }

    /// One LLM call per group whose contents changed. Only while the digest is open, so summaries
    /// never compete with live classification for the local model.
    func refreshSummaries() {
        let pipeline = DecisionPipeline(settings: settings, provider: provider)
        for g in heldGroups {
            let key = g.items.map { $0.notification.id.uuidString }.joined(separator: ",")
            guard summaryKeys[g.app] != key else { continue }
            summaryKeys[g.app] = key
            summaries[g.app] = nil
            let items = g.items.map(\.notification)
            Task {
                let line = await pipeline.summarize(app: g.app, items: items)
                if self.summaryKeys[g.app] == key { self.summaries[g.app] = line }
            }
        }
    }

    func release(_ d: StoredDecision) {
        try? store?.setStatus(notificationID: d.notification.id, .released)
        log.debug("release: \(d.notification.app) id=\(d.notification.id.uuidString.prefix(8))")
        let n = d.notification
        deliver(id: n.id.uuidString, title: n.title.isEmpty ? n.app : "\(n.app): \(n.title)", subtitle: n.subtitle, body: n.body)
        refresh()
    }

    func releaseAll(app: String) {
        releaseMany(held.filter { $0.notification.app == app })
    }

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
        if let until = settings.pausedUntil, until <= now {
            settings.pausedUntil = nil
            log.debug("pause: timed pause ended")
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
        refresh()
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
            summaryKeys = [:]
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
        if trusted && !monitor.isRunning { monitor.start() }
        if !trusted && monitor.isRunning { monitor.stop() }
        screenRecordingGranted = ContextDetector.screenRecordingGranted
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

    /// Short text next to the menu bar icon: state and score.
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
        let score = String(format: "%.2f", focus.score).replacingOccurrences(of: "0.", with: ".")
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

    var menuIcon: String {
        if !healthIssues.isEmpty { return "exclamationmark.triangle.fill" }
        switch settings.effectiveMode() {
        case .paused: return "bell.slash"
        case .shadow: return "eye"
        case .active: return held.isEmpty ? "bell" : "bell.badge"
        }
    }
}
