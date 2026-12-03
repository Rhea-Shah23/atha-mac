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
    You triage macOS notifications for one person. For each notification decide:
    - "show": they should see it now.
    - "hold": hide it now and put it in a digest they read later.

    Show: direct messages or mentions that likely need a timely reply, anything time-sensitive \
    (a meeting starting soon, a verification or 2FA code, a delivery arriving now, an alarm or reminder), \
    security or account alerts, failures of things they are running, and messages from people in a \
    conversation they are clearly in.
    Hold: promotions, marketing, newsletters, social media likes and follows, recommendations, \
    automated FYIs, low-stakes group chatter, and routine updates that can wait an hour.
    Context matters: in a meeting or focused work the bar for "show" is higher; when idle it is lower.

    Reply with ONLY a JSON object, no prose and no code fence:
    {"action": "show" or "hold", "importance": integer 0-10, "reason": "<one short sentence>"}
    """

    public static func user(for n: NotificationItem, context: ContextSnapshot) -> String {
        var lines = ["Notification:", "- App: \(n.app)"]
        if !n.title.isEmpty { lines.append("- Title: \(n.title)") }
        if !n.subtitle.isEmpty { lines.append("- Subtitle: \(n.subtitle)") }
        if !n.body.isEmpty { lines.append("- Body: \(n.body)") }
        if n.timeSensitive { lines.append("- Marked time-sensitive by the app") }
        lines.append("")
        lines.append("Context: \(context.promptDescription)")
        if context.hasScreenshot { lines.append("A screenshot of the frontmost window is attached.") }
        return lines.joined(separator: "\n")
    }

    public static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "action": ["type": "string", "enum": ["show", "hold"]],
            "importance": ["type": "integer", "minimum": 0, "maximum": 10],
            "reason": ["type": "string"],
        ],
        "required": ["action", "importance", "reason"],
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
