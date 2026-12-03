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
    public var vipSenders: [String] = []
    public var keywords: [String] = ["urgent", "on-call"]
    public var retentionDays: Int = 7
    /// Fast-path HOLD while a meeting app is in a call (not only while presenting).
    public var holdDuringMeetings: Bool = true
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
        if let m = try? c.decodeIfPresent(OperatingMode.self, forKey: .mode) {
            mode = m
        } else if let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Bool.self, forKey: .paused), legacy {
            mode = .paused
        } else {
            mode = d.mode
        }
        holdDuringMeetings = (try? c.decodeIfPresent(Bool.self, forKey: .holdDuringMeetings)) ?? d.holdDuringMeetings
        externalDisplayMeansPresenting = (try? c.decodeIfPresent(Bool.self, forKey: .externalDisplayMeansPresenting)) ?? d.externalDisplayMeansPresenting
        classifierTimeout = min(Self.maxClassifierTimeout, (try? c.decodeIfPresent(Double.self, forKey: .classifierTimeout)) ?? d.classifierTimeout)
    }

    private enum LegacyKeys: String, CodingKey { case paused }

    /// The mode actually in force.
    public func effectiveMode(now: Date = Date()) -> OperatingMode { mode }

    /// Whether a screenshot may be captured and sent for the current provider.
    public var screenshotAllowed: Bool {
        screenshotsEnabled && (provider == .ollama || allowScreenshotsToRemote)
    }
}
