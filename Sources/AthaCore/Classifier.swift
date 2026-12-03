import Foundation

/// A text-completion backend. The pipeline owns prompting and validation; providers only transport.
public protocol ClassifierProvider: Sendable {
    var name: String { get }
    var model: String { get }
    /// `image` is a JPEG of the frontmost window, or nil. `jsonSchema` asks providers that support
    /// constrained decoding to enforce it; nil for free-text calls such as digest summaries.
    func complete(system: String, user: String, image: Data?, jsonSchema: [String: Any]?,
                  timeout: TimeInterval) async throws -> String
}

public enum ClassifierError: Error, CustomStringConvertible {
    case timeout(TimeInterval)
    case http(Int, String)
    case badResponse(String)
    case missingAPIKey

    public var description: String {
        switch self {
        case .timeout(let s): return "timed out after \(String(format: "%.1f", s))s"
        case .http(let code, let body): return "HTTP \(code): \(body.prefix(200))"
        case .badResponse(let s): return "bad response: \(s)"
        case .missingAPIKey: return "no Anthropic API key (Keychain or ANTHROPIC_API_KEY)"
        }
    }
}

public enum ClassifierPrompt {
    public static let system = """
    You rate macOS notifications for one person. Rate how important the notification is on an absolute \
    scale, independent of what they are doing; the app compares your rating with a threshold that rises \
    with their focus.

    Importance scale:
    0-2  junk: promotions, marketing, sales, newsletters, social media likes/follows, recommendations
    3-4  FYI: automated updates, low-stakes group chatter, things that can wait for a daily digest
    5-6  normal: personal messages and work updates worth seeing within a few hours
    7-8  needs attention soon: direct requests or questions to them, failures in things they own or are \
    working on, deadlines today
    9    urgent: time-critical, someone blocked on them right now
    10   emergency

    Marketing urgency ("ends tonight", "last chance", "limited time") does not make something important: \
    a sale is always 0-2.

    Calibration examples:
    - Shopping: "Flash sale! 40% off ends tonight" -> 1
    - Instagram: "alex and 12 others liked your photo" -> 1
    - Mail: "Your weekly newsletter is here" -> 2
    - GitHub: "Dependabot opened 3 pull requests" -> 3
    - Slack #general: "lunch is in the kitchen" -> 3
    - Messages, from a friend: "are you free this weekend?" -> 5
    - Slack, direct message: "can you review my PR today?" -> 7
    - GitHub: "CI failed on main" while they are coding -> 8, related
    - Slack, direct message: "prod is down, need you on the call now" -> 9

    Set "related_to_current_task" to true only when the notification is clearly about what they are doing \
    right now (for example a CI failure or code review while they are coding). Otherwise false.
    "action" is your own view: "show" if importance meets the threshold given, else "hold".

    Reply with ONLY a JSON object, no prose and no code fence:
    {"action": "show" or "hold", "importance": integer 0-10, "related_to_current_task": true or false, "reason": "<one short sentence>"}
    """

    public static func user(for n: NotificationItem, context: ContextSnapshot, threshold: Int? = nil) -> String {
        var lines = ["Notification:", "- App: \(n.app)"]
        if !n.title.isEmpty { lines.append("- Title: \(n.title)") }
        if !n.subtitle.isEmpty { lines.append("- Subtitle: \(n.subtitle)") }
        if !n.body.isEmpty { lines.append("- Body: \(n.body)") }
        if n.timeSensitive { lines.append("- Marked time-sensitive by the app") }
        lines.append("")
        lines.append("Context: \(context.promptDescription)")
        if let threshold { lines.append("Threshold to show right now: importance \(threshold)") }
        if context.hasScreenshot { lines.append("A screenshot of the frontmost window is attached.") }
        return lines.joined(separator: "\n")
    }

    public static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "action": ["type": "string", "enum": ["show", "hold"]],
            "importance": ["type": "integer", "minimum": 0, "maximum": 10],
            "related_to_current_task": ["type": "boolean"],
            "reason": ["type": "string"],
        ],
        "required": ["action", "importance", "related_to_current_task", "reason"],
    ]

    public static let summarySystem = """
    Summarize a batch of notifications from one app in ONE short line (max 15 words) a busy person can \
    skim. No preamble, no quotes, no trailing period needed.
    """

    public static func summaryUser(app: String, items: [NotificationItem]) -> String {
        let list = items.prefix(20).map { n in
            "- " + [n.title, n.subtitle, n.body].filter { !$0.isEmpty }.joined(separator: " / ")
        }
        return "App: \(app)\nNotifications:\n" + list.joined(separator: "\n")
    }
}

/// Runs `op` with a hard deadline. URLSession timeouts alone do not bound total time.
public func withTimeout<T: Sendable>(_ seconds: TimeInterval, _ op: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await op() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw ClassifierError.timeout(seconds)
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
