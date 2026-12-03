import Foundation

/// SHOW/HOLD decision, in this order:
///   0. paused                  -> SHOW
///   1. protected (security codes, calls, calendar soon), VIPs, keywords -> SHOW (beats everything below)
///   1b. per-app rule: always show -> SHOW, always hold -> HOLD
///   2. macOS Focus is on       -> SHOW: macOS already filtered, so whatever got through was allowed by you
///   3. presenting / sharing    -> HOLD without an LLM call (your screen is visible to others)
///   4. classifier              -> importance (+1 if related to the current task) vs the focus threshold
///   any failure                -> SHOW
public struct DecisionPipeline: Sendable {
    public var settings: AppSettings
    public var provider: ClassifierProvider?

    public init(settings: AppSettings, provider: ClassifierProvider?) {
        self.settings = settings
        self.provider = provider
    }

    /// `screenshot` is called only when the classifier stage runs and screenshots are allowed,
    /// so rule and fast-path decisions never pay for a capture.
    public func decide(_ n: NotificationItem, context: ContextSnapshot,
                       screenshot: (@Sendable () async -> Data?)? = nil, examples: [StoredDecision] = []) async -> Decision {
        let start = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(start) * 1000) }
        let (threshold, band) = settings.thresholds.threshold(state: context.focusState, score: context.focusScore)
        // Every decision carries the state, score and threshold for the log and the Review window.
        func make(_ action: Action, importance: Int? = nil, _ reason: String, _ source: DecisionSource,
                  provider: ClassifierProvider? = nil, related: Bool = false) -> Decision {
            Decision(action: action, importance: importance, reason: reason, source: source, provider: provider?.name,
                     model: provider?.model, latencyMs: ms(), focusState: context.focusState, focusScore: context.focusScore,
                     threshold: threshold, thresholdBand: band, related: related)
        }

        if settings.effectiveMode() == .paused {
            return make(.show, "Atha is paused", .paused)
        }
        if let reason = ProtectionRules.protectedReason(n, settings.protection) {
            return make(.show, importance: 10, reason, .rule)
        }
        let rules = RuleEngine(vipSenders: settings.vipSenders, keywords: settings.keywords)
        if let reason = rules.alwaysShowReason(for: n) {
            return make(.show, importance: 10, reason, .rule)
        }
        switch settings.appRule(for: n) {
        case .alwaysShow: return make(.show, "\(n.app) is set to always show", .rule)
        case .alwaysHold: return make(.hold, "\(n.app) is set to always hold", .rule)
        case .decide: break
        }
        if context.macFocusOn == true {
            return make(.show, "Allowed through your macOS Focus", .rule)
        }
        if let reason = fastPathHoldReason(context) {
            return make(.hold, reason, .fastPath)
        }
        guard let provider else {
            return make(.show, "No classifier configured; showing by default", .fallback)
        }
        let image = settings.screenshotAllowed ? await screenshot?() : nil
        var ctx = context
        ctx.hasScreenshot = image != nil
        var user = ClassifierPrompt.user(for: n, context: ctx, threshold: threshold)
        if let section = FeedbackExamples.promptSection(examples) { user = section + "\n\n" + user }
        let exampleIDs = examples.map(\.id)
        let prompt = user
        do {
            let raw = try await withTimeout(settings.classifierTimeout) {
                try await provider.complete(system: ClassifierPrompt.system, user: prompt, image: image,
                                            jsonSchema: ClassifierPrompt.schema, timeout: settings.classifierTimeout)
            }
            do {
                let out = try ClassifierOutputParser.parse(raw)
                let effective = min(10, out.importance + (out.related ? 1 : 0))
                let action: Action = effective >= threshold ? .show : .hold
                let state = context.focusState?.rawValue ?? "unknown state"
                let comparison = "importance \(effective)\(out.related ? " incl. +1 related" : "") \(action == .show ? "≥" : "<") \(threshold) in \(state)"
                var d = make(action, importance: effective, "\(out.reason) (\(comparison))", .classifier,
                             provider: provider, related: out.related)
                d.exampleIDs = exampleIDs
                return d
            } catch {
                return make(.show, "Classifier output rejected (\(error)); showing by default. Raw: \(raw.prefix(120))",
                            .fallback, provider: provider)
            }
        } catch {
            return make(.show, "Classifier failed (\(error)); showing by default", .fallback, provider: provider)
        }
    }

    func fastPathHoldReason(_ c: ContextSnapshot) -> String? {
        if let p = c.presentingReason { return "Presenting (\(p)): holding everything not covered by a rule" }
        if let s = c.screenSharingReason { return "Screen sharing (\(s)): holding everything not covered by a rule" }
        return nil
    }
}
