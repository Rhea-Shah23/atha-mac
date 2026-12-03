import Foundation

public enum ProviderKind: String, Codable, CaseIterable, Sendable {
    case ollama, anthropic
    public var displayName: String { self == .ollama ? "Local (Ollama)" : "Anthropic API" }
}

/// Shadow: decide and log every banner but never dismiss (default on first launch, for calibration).
/// Active: dismiss held banners. Paused: decide nothing, show everything.
public enum OperatingMode: String, Codable, CaseIterable, Sendable {
    case shadow, active, paused
    public var label: String {
        switch self { case .shadow: return "Shadow"; case .active: return "Active"; case .paused: return "Paused" }
    }
}

/// Per-app override, keyed by the app name on the banner.
public enum AppRule: String, Codable, CaseIterable, Sendable {
    case alwaysShow, decide, alwaysHold
    public var label: String {
        switch self { case .alwaysShow: return "Always show"; case .decide: return "Let Atha decide"; case .alwaysHold: return "Always hold" }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var mode: OperatingMode = .shadow
    public var provider: ProviderKind = .ollama
    public var ollamaURL: String = "http://localhost:11434"
    public var ollamaModel: String = "llama3.2:3b"
    public var anthropicModel: String = "claude-haiku-5-5"
    /// Capture the frontmost window with ScreenCaptureKit and attach it to the classifier request.
    public var screenshotsEnabled: Bool = false
    /// Screenshots never go to a remote provider unless this is also on.
    public var allowScreenshotsToRemote: Bool = false
    /// Timed pause ("Pause for 1 hour"); the mode is paused until this time.
    public var pausedUntil: Date?
    /// Categories that are never held (calendar soon, calls, security codes), with editable app lists.
    public var protection = ProtectionSettings()
    /// When the digest is delivered.
    public var digest = DigestSchedule()
    /// App name -> rule. Apps not listed are decided by Atha.
    public var appRules: [String: AppRule] = [:]
    public var vipSenders: [String] = []
    public var keywords: [String] = ["urgent", "on-call"]
    public var retentionDays: Int = 7
    /// Activity detection: app/domain category maps and which probes are on.
    public var activity = ActivitySettings()
    /// Importance needed to show, by focus band.
    public var thresholds = Thresholds()
    /// "Focus for 30 min" / "I'm free for 30 min".
    public var focusOverride: FocusOverride?
    /// Many people use an external monitor all day, so this is opt-in. Mirroring always counts.
    public var externalDisplayMeansPresenting: Bool = false
    /// Classifier budget in seconds, capped at `maxClassifierTimeout`. On timeout the decision falls back to SHOW.
    public var classifierTimeout: Double = 2.0
    public static let maxClassifierTimeout: Double = 2.0

    public init() {}

    // Tolerant decoding: keys added in later versions fall back to defaults instead of resetting everything.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        provider = (try? c.decodeIfPresent(ProviderKind.self, forKey: .provider)) ?? d.provider
        ollamaURL = (try? c.decodeIfPresent(String.self, forKey: .ollamaURL)) ?? d.ollamaURL
        ollamaModel = (try? c.decodeIfPresent(String.self, forKey: .ollamaModel)) ?? d.ollamaModel
        anthropicModel = (try? c.decodeIfPresent(String.self, forKey: .anthropicModel)) ?? d.anthropicModel
        screenshotsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .screenshotsEnabled)) ?? d.screenshotsEnabled
        allowScreenshotsToRemote = (try? c.decodeIfPresent(Bool.self, forKey: .allowScreenshotsToRemote)) ?? d.allowScreenshotsToRemote
        vipSenders = (try? c.decodeIfPresent([String].self, forKey: .vipSenders)) ?? d.vipSenders
        keywords = (try? c.decodeIfPresent([String].self, forKey: .keywords)) ?? d.keywords
        retentionDays = (try? c.decodeIfPresent(Int.self, forKey: .retentionDays)) ?? d.retentionDays
        pausedUntil = try? c.decodeIfPresent(Date.self, forKey: .pausedUntil)
        protection = (try? c.decodeIfPresent(ProtectionSettings.self, forKey: .protection)) ?? d.protection
        appRules = (try? c.decodeIfPresent([String: AppRule].self, forKey: .appRules)) ?? d.appRules
        digest = (try? c.decodeIfPresent(DigestSchedule.self, forKey: .digest)) ?? d.digest
        if let m = try? c.decodeIfPresent(OperatingMode.self, forKey: .mode) {
            mode = m
        } else if let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Bool.self, forKey: .paused), legacy {
            mode = .paused
        } else {
            mode = d.mode
        }
        activity = (try? c.decodeIfPresent(ActivitySettings.self, forKey: .activity)) ?? d.activity
        thresholds = (try? c.decodeIfPresent(Thresholds.self, forKey: .thresholds)) ?? d.thresholds
        focusOverride = try? c.decodeIfPresent(FocusOverride.self, forKey: .focusOverride)
        externalDisplayMeansPresenting = (try? c.decodeIfPresent(Bool.self, forKey: .externalDisplayMeansPresenting)) ?? d.externalDisplayMeansPresenting
        classifierTimeout = min(Self.maxClassifierTimeout, (try? c.decodeIfPresent(Double.self, forKey: .classifierTimeout)) ?? d.classifierTimeout)
    }

    private enum LegacyKeys: String, CodingKey { case paused }

    /// Case-insensitive lookup by the banner's app name (or its macOS source app).
    public func appRule(for n: NotificationItem) -> AppRule {
        for name in [n.app, n.sourceApp] {
            if let r = appRules.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value { return r }
        }
        return .decide
    }

    /// The mode actually in force.
    public func effectiveMode(now: Date = Date()) -> OperatingMode {
        if let until = pausedUntil, until > now { return .paused }
        return mode
    }

    /// Hard limit from banner detection to a decision. Past it, the banner is shown.
    public static let decisionDeadline: TimeInterval = 2.0

    /// Whether a screenshot may be captured and sent for the current provider.
    public var screenshotAllowed: Bool {
        screenshotsEnabled && (provider == .ollama || allowScreenshotsToRemote)
    }
}
