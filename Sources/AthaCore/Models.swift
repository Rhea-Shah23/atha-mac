import Foundation

public enum Action: String, Codable, Sendable, Equatable {
    case show, hold
}

/// Which stage of the pipeline produced a decision. Stored with every decision for auditing.
public enum DecisionSource: String, Codable, Sendable, Equatable {
    case paused        // Atha is paused: everything shows
    case rule          // VIP / keyword always-show rule
    case fastPath      // presenting, screen sharing, or meeting: hold without an LLM call
    case classifier    // LLM decided
    case fallback      // LLM failed (error, timeout, invalid JSON): SHOW by policy
    case unrecognized  // banner format we could not parse: SHOW by policy
}

/// A notification as Atha understands it, after parsing the banner's AX tree.
public struct NotificationItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var receivedAt: Date
    /// The app macOS attributes the banner to (first component of the banner's AX description).
    public var sourceApp: String
    /// The app shown to the user and grouped on in the digest. Usually equals sourceApp; see NotificationParser.
    public var app: String
    public var title: String
    public var subtitle: String
    public var body: String
    public var timeSensitive: Bool
    /// Notification Center's own identifier for the banner (stable across banner and history views).
    public var bannerID: String
    /// Forwarded from the iPhone by macOS ("…, from iPhone"); the app usually is not on this Mac.
    public var fromIPhone: Bool

    public init(id: UUID = UUID(), receivedAt: Date = Date(), sourceApp: String, app: String, title: String,
                subtitle: String = "", body: String, timeSensitive: Bool = false, bannerID: String = "", fromIPhone: Bool = false) {
        self.id = id; self.receivedAt = receivedAt; self.sourceApp = sourceApp; self.app = app
        self.title = title; self.subtitle = subtitle; self.body = body
        self.timeSensitive = timeSensitive; self.bannerID = bannerID; self.fromIPhone = fromIPhone
    }

    /// All user-visible text, for rule matching.
    public var searchableText: String { [title, subtitle, body].filter { !$0.isEmpty }.joined(separator: "\n") }
}

public struct Decision: Codable, Sendable, Equatable {
    public var action: Action
    public var importance: Int?
    public var reason: String
    public var source: DecisionSource
    public var provider: String?
    public var model: String?
    public var latencyMs: Int
    /// Focus state and score the decision was made in, and the importance threshold that applied.
    public var focusState: FocusState?
    public var focusScore: Double?
    public var threshold: Int?
    public var thresholdBand: Thresholds.Band?
    /// The classifier said the notification relates to the current task (importance got a +1 boost).
    public var related: Bool
    /// Reviewed decisions (by id) given to the classifier as few-shot examples.
    public var exampleIDs: [Int64] = []

    public init(action: Action, importance: Int? = nil, reason: String, source: DecisionSource,
                provider: String? = nil, model: String? = nil, latencyMs: Int = 0, focusState: FocusState? = nil,
                focusScore: Double? = nil, threshold: Int? = nil, thresholdBand: Thresholds.Band? = nil, related: Bool = false) {
        self.action = action; self.importance = importance; self.reason = reason; self.source = source
        self.provider = provider; self.model = model; self.latencyMs = latencyMs
        self.focusState = focusState; self.focusScore = focusScore; self.threshold = threshold
        self.thresholdBand = thresholdBand; self.related = related
    }
}

public enum NotificationStatus: String, Codable, Sendable {
    case pending, shown, held, released
    /// Shadow mode decided HOLD but left the banner on screen.
    case wouldHold = "would_hold"
    /// Opened in its app from the digest.
    case opened
}
