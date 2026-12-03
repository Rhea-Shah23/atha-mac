import AppKit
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

    let store: Store?
    private let monitor = BannerMonitor()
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

        monitor.onBanner = { [weak self] c in self?.handle(c) }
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
            MainActor.assumeIsolated { self?.refreshContext() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.purge() }
        })
        // Keep the local model resident (Ollama keep_alive is 1h) so decisions stay fast.
        timers.append(Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleWarmUp(delay: 0) }
        })
        refreshContext()
    }

    // MARK: pipeline

    private func handle(_ c: BannerCandidate) {
        let detectedAt = Date()
        guard let item = NotificationParser.parse(c, now: detectedAt, remapSimulated: DevMode.isOn) else {
            // Structure only, no text: which labeled fields exist and how many unlabeled texts there were.
            log.debug("detect: UNRECOGNIZED banner format, leaving it visible. subrole=\(c.subrole) fields=\(c.labeled.keys.sorted()) unlabeled=\(c.unlabeled.count) desc_chars=\(c.desc.count)")
            return
        }
        if item.sourceApp == "Atha" { return } // our own re-delivered (released) notifications
        log.debug("detect: [\(c.subrole)] app=\(item.app.debugDescription) source=\(item.sourceApp.debugDescription) chars=\(item.title.count)/\(item.subtitle.count)/\(item.body.count) id=\(item.id.uuidString.prefix(8))")

        let settings = self.settings
        let pipeline = DecisionPipeline(settings: settings, provider: provider)
        let pretend = (meeting: pretendMeeting, presenting: pretendPresenting)
        Task {
            let ctx = await Task.detached { Self.currentContext(settings: settings, pretend: pretend, logSignals: true) }.value
            let decision = await pipeline.decide(item, context: ctx,
                                                 screenshot: { await ContextDetector.captureFrontmostWindow() })
            var dismissed: Bool?
            if decision.action == .hold { dismissed = self.monitor.dismiss(c) }
            let total = Int(Date().timeIntervalSince(detectedAt) * 1000)
            self.log.debug("decide: \(decision.action.rawValue.uppercased()) [\(decision.source.rawValue)] \(item.app) id=\(item.id.uuidString.prefix(8)) importance=\(decision.importance.map(String.init) ?? "-") llm/pipeline=\(decision.latencyMs)ms detect->done=\(total)ms\(dismissed.map { " dismissed=\($0)" } ?? "")")
            self.log.decision(item, decision, context: ctx, dismissed: dismissed, totalMs: total)
            do { try self.store?.record(item, decision: decision, context: ctx) } catch { self.log.debug("store: \(error)") }
            self.context = ctx
            self.refresh()
        }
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
        let settings = self.settings
        let pretend = (meeting: pretendMeeting, presenting: pretendPresenting)
        Task {
            let ctx = await Task.detached { Self.currentContext(settings: settings, pretend: pretend) }.value
            if ctx != self.context { self.context = ctx }
        }
    }

    // MARK: digest

    func refresh() {
        guard let store else { return }
        held = (try? store.held()) ?? []
        recent = (try? store.recent(limit: 150)) ?? []
        if digestVisible { refreshSummaries() }
    }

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
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else {
                AthaLog.shared.debug("release: notification permission not granted; marked released without re-delivery")
                return
            }
            let content = UNMutableNotificationContent()
            content.title = n.title.isEmpty ? n.app : "\(n.app): \(n.title)"
            content.subtitle = n.subtitle
            content.body = n.body
            center.add(UNNotificationRequest(identifier: n.id.uuidString, content: content, trigger: nil))
        }
        refresh()
    }

    func releaseAll(app: String) {
        for d in held where d.notification.app == app { release(d) }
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
        if old.paused != settings.paused { log.debug("settings: paused=\(settings.paused)") }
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
        s.paused = false; s.vipSenders = []; s.keywords = []
        let sample = NotificationItem(sourceApp: "Shopping", app: "Shopping", title: "", body: "Flash sale! 30% off sneakers ends tonight")
        let d = await DecisionPipeline(settings: s, provider: provider).decide(sample, context: ContextSnapshot(frontmostApp: "Xcode"))
        return "\(d.action.rawValue.uppercased()) (importance \(d.importance.map(String.init) ?? "-"), \(d.latencyMs) ms, \(d.source.rawValue)): \(d.reason)"
    }

    // MARK: permissions

    private func checkPermissions() {
        let trusted = AXIsProcessTrusted()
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
        if settings.paused { return "Paused: everything shows" }
        switch context?.mode ?? .normal {
        case .normal: return "Active · normal mode"
        case .meeting: return "Active · in a meeting (\(context?.meetingApp ?? ""))"
        case .presenting: return "Active · presenting: holding all"
        }
    }

    var providerLine: String {
        settings.provider == .ollama ? "Local · \(settings.ollamaModel)" : "Anthropic · \(settings.anthropicModel)"
    }

    var menuIcon: String {
        if !axTrusted { return "exclamationmark.triangle" }
        if settings.paused { return "bell.slash" }
        return held.isEmpty ? "bell" : "bell.badge"
    }
}
