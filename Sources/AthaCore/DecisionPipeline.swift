import Foundation

/// SHOW/HOLD decision, in this order:
///   0. paused            -> SHOW
///   1. protected (security codes, calls, calendar soon), VIPs, keywords -> SHOW (beats everything below)
///   2. fast path         -> HOLD when presenting / screen sharing (and in meetings, if enabled); no LLM call
///   3. LLM classifier    -> its validated answer; any failure -> SHOW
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
                       screenshot: (@Sendable () async -> Data?)? = nil) async -> Decision {
        let start = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(start) * 1000) }

        if settings.effectiveMode() == .paused {
            return Decision(action: .show, reason: "Atha is paused", source: .paused, latencyMs: ms())
        }
        if let reason = ProtectionRules.protectedReason(n, settings.protection) {
            return Decision(action: .show, importance: 10, reason: reason, source: .rule, latencyMs: ms())
        }
        let rules = RuleEngine(vipSenders: settings.vipSenders, keywords: settings.keywords)
        if let reason = rules.alwaysShowReason(for: n) {
            return Decision(action: .show, importance: 10, reason: reason, source: .rule, latencyMs: ms())
        }
        if let reason = fastPathHoldReason(context) {
            return Decision(action: .hold, reason: reason, source: .fastPath, latencyMs: ms())
        }
        guard let provider else {
            return Decision(action: .show, reason: "No classifier configured; showing by default", source: .fallback,
                            latencyMs: ms())
        }
        let image = settings.screenshotAllowed ? await screenshot?() : nil
        var ctx = context
        ctx.hasScreenshot = image != nil
        let user = ClassifierPrompt.user(for: n, context: ctx)
        do {
            let raw = try await withTimeout(settings.classifierTimeout) {
                try await provider.complete(system: ClassifierPrompt.system, user: user, image: image,
                                            jsonSchema: ClassifierPrompt.schema, timeout: settings.classifierTimeout)
            }
            do {
                let out = try ClassifierOutputParser.parse(raw)
                return Decision(action: out.action, importance: out.importance, reason: out.reason, source: .classifier,
                                provider: provider.name, model: provider.model, latencyMs: ms())
            } catch {
                return Decision(action: .show, reason: "Classifier output rejected (\(error)); showing by default. Raw: \(raw.prefix(120))",
                                source: .fallback, provider: provider.name, model: provider.model, latencyMs: ms())
            }
        } catch {
            return Decision(action: .show, reason: "Classifier failed (\(error)); showing by default",
                            source: .fallback, provider: provider.name, model: provider.model, latencyMs: ms())
        }
    }

    func fastPathHoldReason(_ c: ContextSnapshot) -> String? {
        if let p = c.presentingReason { return "Presenting (\(p)): holding everything not covered by a rule" }
        if let s = c.screenSharingReason { return "Screen sharing (\(s)): holding everything not covered by a rule" }
        if settings.holdDuringMeetings, let m = c.meetingApp { return "In a meeting (\(m)): holding everything not covered by a rule" }
        return nil
    }

    /// One-line digest summary for a group; falls back to a count on any failure.
    public func summarize(app: String, items: [NotificationItem]) async -> String {
        let fallback = "\(items.count) notification\(items.count == 1 ? "" : "s") from \(app)"
        guard let provider, !items.isEmpty else { return fallback }
        do {
            let raw = try await withTimeout(15) {
                try await provider.complete(system: ClassifierPrompt.summarySystem,
                                            user: ClassifierPrompt.summaryUser(app: app, items: items),
                                            image: nil, jsonSchema: nil, timeout: 15)
            }
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: "\n").first?
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")) ?? ""
            return line.isEmpty ? fallback : String(line.prefix(140))
        } catch {
            return fallback
        }
    }
}
