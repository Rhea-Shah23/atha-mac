import Foundation

/// Takes one detected banner through parse -> context -> decision -> (dismiss) -> record.
/// System access is injected so the whole path, including shadow mode, is unit-testable.
@MainActor
public final class BannerProcessor {
    public struct Outcome: Sendable {
        public var item: NotificationItem
        public var decision: Decision
        public var context: ContextSnapshot
        public var mode: OperatingMode
        /// nil when no dismissal was attempted (SHOW, or shadow mode).
        public var dismissed: Bool?
        public var totalMs: Int
        public var decisionID: Int64?
    }

    public var settings: () -> AppSettings
    public var provider: () -> ClassifierProvider?
    public var context: @Sendable () async -> ContextSnapshot
    public var screenshot: (@Sendable () async -> Data?)?
    /// Must close the banner and report success. Called on the main actor, only in active mode.
    public var dismiss: (BannerCandidate) -> Bool
    public var remapSimulated: Bool = false
    public var onOutcome: ((Outcome) -> Void)?
    /// Few-shot examples for a notification (the user's reviewed decisions).
    public var examples: ((NotificationItem, FocusState?) -> [StoredDecision])?
    let store: Store?
    let log: AthaLog?

    public private(set) var processedCount = 0
    public private(set) var unrecognizedCount = 0
    /// Health events: unrecognized format, and the result of every dismissal attempt.
    public var onUnrecognized: (() -> Void)?
    public var onDismissResult: ((Bool) -> Void)?
    /// Overridable for tests.
    public var deadline: TimeInterval = AppSettings.decisionDeadline
    /// Banners that update in place within this window keep their earlier decision (no new LLM call).
    public static let updateWindow: TimeInterval = 30
    private var recentDecisions: [String: (at: Date, decision: Decision)] = [:]

    public init(store: Store?, log: AthaLog? = AthaLog.shared, settings: @escaping () -> AppSettings,
                provider: @escaping () -> ClassifierProvider?, context: @escaping @Sendable () async -> ContextSnapshot,
                dismiss: @escaping (BannerCandidate) -> Bool) {
        self.store = store; self.log = log; self.settings = settings; self.provider = provider
        self.context = context; self.dismiss = dismiss
    }

    @discardableResult
    public func process(_ c: BannerCandidate, detectedAt: Date = Date()) async -> Outcome? {
        guard let item = NotificationParser.parse(c, now: detectedAt, remapSimulated: remapSimulated) else {
            unrecognizedCount += 1
            onUnrecognized?()
            // Structure only, never text.
            log?.debug("detect: UNRECOGNIZED banner format, leaving it visible. subrole=\(c.subrole) fields=\(c.labeled.keys.sorted()) unlabeled=\(c.unlabeled.count) desc_chars=\(c.desc.count)")
            return nil
        }
        if item.sourceApp == "Atha" { return nil } // our own re-delivered (released) notifications
        log?.debug("detect: [\(c.subrole)] app=\(item.app.debugDescription) source=\(item.sourceApp.debugDescription) chars=\(item.title.count)/\(item.subtitle.count)/\(item.body.count) id=\(item.id.uuidString.prefix(8))")

        let settings = self.settings()
        let mode = settings.effectiveMode(now: detectedAt)
        let pipeline = DecisionPipeline(settings: settings, provider: provider())
        // Context and decision share one hard deadline; anything slower is shown.
        let contextFn = context, screenshotFn = screenshot
        let examplesFn = examples
        var ctx: ContextSnapshot
        var decision: Decision
        recentDecisions = recentDecisions.filter { detectedAt.timeIntervalSince($0.value.at) < Self.updateWindow }
        if let prior = recentDecisions[c.bannerID] {
            // Same banner, new text (a download finishing, a message edited): keep the decision steady.
            ctx = (try? await withTimeout(deadline) { await contextFn() }) ?? ContextSnapshot()
            decision = prior.decision
            decision.reason = "Updated in place; keeping the decision from \(Int(detectedAt.timeIntervalSince(prior.at)))s ago. \(prior.decision.reason)"
            decision.latencyMs = 0
        } else {
            do {
                (ctx, decision) = try await withTimeout(deadline) {
                    let ctx = await contextFn()
                    let shots = await MainActor.run { examplesFn?(item, ctx.focusState) ?? [] }
                    return (ctx, await pipeline.decide(item, context: ctx, screenshot: screenshotFn, examples: shots))
                }
            } catch {
                ctx = ContextSnapshot()
                decision = Decision(action: .show, reason: "No decision within \(String(format: "%.1f", deadline))s; showing by default",
                                    source: .fallback, latencyMs: Int(deadline * 1000))
            }
        }

        if decision.source != .paused { recentDecisions[c.bannerID] = (detectedAt, decision) }
        var dismissed: Bool?
        if decision.action == .hold && mode == .active {
            dismissed = c.closeAction == nil ? false : dismiss(c)
            onDismissResult?(dismissed!)
        }
        let total = Int(Date().timeIntervalSince(detectedAt) * 1000)
        processedCount += 1

        log?.debug("decide: \(decision.action.rawValue.uppercased())\(mode == .shadow && decision.action == .hold ? " (shadow: left visible)" : "") [\(decision.source.rawValue)] \(item.app) id=\(item.id.uuidString.prefix(8)) importance=\(decision.importance.map(String.init) ?? "-") pipeline=\(decision.latencyMs)ms detect->done=\(total)ms\(dismissed.map { " dismissed=\($0)" } ?? "")")
        log?.decision(item, decision, context: ctx, dismissed: dismissed, totalMs: total, mode: mode)
        var id: Int64?
        do {
            id = try store?.record(item, decision: decision, context: ctx, mode: mode, dismissed: dismissed, totalMs: total)
        } catch {
            log?.debug("store: \(error)")
        }
        let outcome = Outcome(item: item, decision: decision, context: ctx, mode: mode, dismissed: dismissed,
                              totalMs: total, decisionID: id)
        onOutcome?(outcome)
        return outcome
    }
}
