import Foundation

/// When digests are delivered.
public struct DigestSchedule: Codable, Equatable, Sendable {
    /// Times of day as "HH:mm", local time.
    public var times: [String] = ["12:00", "17:00"]
    /// Morning brief of everything held since the last delivery (overnight). nil turns it off.
    public var morningBrief: String? = "08:30"
    public var afterMeetings = true

    public init() {}

    public enum Kind: String, Codable, Sendable { case scheduled, morning, meetingEnd = "meeting_end", manual }

    /// Which delivery is due at `now`, given the last time a delivery was made (or checked and skipped).
    /// A slot is due once `now` passes it and the last delivery was before it; slots missed while the Mac
    /// slept are delivered once on wake. The morning slot wins when both are due.
    public func due(now: Date, lastDelivery: Date?, calendar: Calendar = .current) -> Kind? {
        func slot(_ hhmm: String) -> Date? {
            let p = hhmm.split(separator: ":").compactMap { Int($0) }
            guard p.count == 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
            return calendar.date(bySettingHour: p[0], minute: p[1], second: 0, of: now)
        }
        let last = lastDelivery ?? .distantPast
        if let m = morningBrief.flatMap(slot), now >= m, last < m { return .morning }
        for t in times.compactMap(slot) where now >= t && last < t { return .scheduled }
        return nil
    }
}

/// A group of held notifications from one thread or sender.
public struct DigestGroup: Identifiable, Sendable {
    public var app: String
    /// Sender or conversation (the banner title, or subtitle when there is no title).
    public var thread: String
    public var items: [StoredDecision]
    public var id: String { "\(app)|\(thread)" }
    public var topImportance: Int { items.compactMap(\.decision.importance).max() ?? 0 }
    public var latest: Date { items.map(\.notification.receivedAt).max() ?? .distantPast }
}

public enum DigestBuilder {
    /// Groups by app + thread, ranks groups by their most important item then recency, items newest first.
    public static func groups(_ items: [StoredDecision]) -> [DigestGroup] {
        Dictionary(grouping: items) { d -> String in "\(d.notification.app)|\(thread(d.notification))" }
            .map { _, v in
                DigestGroup(app: v[0].notification.app, thread: thread(v[0].notification),
                            items: v.sorted { ($0.decision.importance ?? 0, $0.notification.receivedAt) > ($1.decision.importance ?? 0, $1.notification.receivedAt) })
            }
            .sorted { ($0.topImportance, $0.latest) > ($1.topImportance, $1.latest) }
    }

    static func thread(_ n: NotificationItem) -> String {
        let t = n.title.isEmpty ? n.subtitle : n.title
        return t.isEmpty ? "(no sender)" : t
    }
}

/// The three-part summary at the top of the digest.
public struct DigestSummary: Equatable, Sendable {
    public var headline: String
    public var needsDecision: [UUID]
    public var informational: [UUID]
    public var ignore: [UUID]
    /// true when the model's answer was used, false for the importance-based fallback.
    public var fromModel: Bool
}

public enum DigestSummarizer {
    static let system = """
    You summarize a person's held notifications into a short digest. Sort every item into exactly one bucket:
    "needs_decision": someone is waiting on them or something needs an action or reply;
    "informational": worth knowing, no action needed;
    "ignore": promotions, noise, things that can be skipped.
    Then write "summary": one or two short sentences saying what needs a decision first.
    Refer to items by their number. Reply with ONLY JSON:
    {"summary": "...", "needs_decision": [numbers], "informational": [numbers], "ignore": [numbers]}
    """
    static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "summary": ["type": "string"],
            "needs_decision": ["type": "array", "items": ["type": "integer"]],
            "informational": ["type": "array", "items": ["type": "integer"]],
            "ignore": ["type": "array", "items": ["type": "integer"]],
        ],
        "required": ["summary", "needs_decision", "informational", "ignore"],
    ]

    static func prompt(_ items: [StoredDecision]) -> String {
        items.prefix(40).enumerated().map { i, d in
            let n = d.notification
            let text = [n.title, n.subtitle, String(n.body.prefix(160))].filter { !$0.isEmpty }.joined(separator: " / ")
            return "\(i + 1). [\(n.app)] \(text) (importance \(d.decision.importance.map(String.init) ?? "?"))"
        }.joined(separator: "\n")
    }

    /// Importance-only buckets: 6+ needs a decision, 3-5 informational, 0-2 ignore.
    public static func fallback(_ items: [StoredDecision]) -> DigestSummary {
        var s = DigestSummary(headline: "", needsDecision: [], informational: [], ignore: [], fromModel: false)
        for d in items {
            let i = d.decision.importance ?? 4
            if i >= 6 { s.needsDecision.append(d.notification.id) } else if i >= 3 { s.informational.append(d.notification.id) } else { s.ignore.append(d.notification.id) }
        }
        s.headline = "\(items.count) held: \(s.needsDecision.count) may need a decision, \(s.informational.count) informational, \(s.ignore.count) to skip."
        return s
    }

    /// Parses the model's answer. Items it leaves out fall back to their importance bucket; bad JSON falls back entirely.
    static func parse(_ raw: String, items: [StoredDecision]) -> DigestSummary? {
        let text = ClassifierOutputParser.stripCodeFence(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let headline = (obj["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !headline.isEmpty
        else { return nil }
        let considered = Array(items.prefix(40))
        var assigned = Set<Int>()
        func ids(_ key: String) -> [UUID] {
            ((obj[key] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue }.compactMap { n in
                guard (1...considered.count).contains(n), !assigned.contains(n) else { return nil }
                assigned.insert(n)
                return considered[n - 1].notification.id
            }
        }
        var s = DigestSummary(headline: String(headline.prefix(300)), needsDecision: ids("needs_decision"),
                              informational: ids("informational"), ignore: ids("ignore"), fromModel: true)
        let leftovers = items.enumerated().filter { !assigned.contains($0.offset + 1) }.map(\.element)
        let fb = fallback(leftovers)
        s.needsDecision += fb.needsDecision; s.informational += fb.informational; s.ignore += fb.ignore
        return applyGuardrails(s, items: items)
    }

    /// The classifier already rated each item. Junk (0-2) is always "ignore", and "needs a decision" needs 5+,
    /// whatever the summary model said: small models bucket loosely.
    static func applyGuardrails(_ s: DigestSummary, items: [StoredDecision]) -> DigestSummary {
        let importance = Dictionary(items.map { ($0.notification.id, $0.decision.importance ?? 4) }, uniquingKeysWith: { a, _ in a })
        var out = s
        out.needsDecision = []; out.informational = []; out.ignore = []
        for (bucket, ids) in [(0, s.needsDecision), (1, s.informational), (2, s.ignore)] {
            for id in ids {
                let i = importance[id] ?? 4
                let target = i <= 2 ? 2 : (bucket == 0 && i < 5 ? 1 : bucket)
                switch target { case 0: out.needsDecision.append(id); case 1: out.informational.append(id); default: out.ignore.append(id) }
            }
        }
        return out
    }

    public static func summarize(_ items: [StoredDecision], provider: ClassifierProvider?) async -> DigestSummary {
        guard !items.isEmpty else { return DigestSummary(headline: "Nothing held.", needsDecision: [], informational: [], ignore: [], fromModel: false) }
        guard let provider else { return fallback(items) }
        let user = prompt(items)
        do {
            let raw = try await withTimeout(20) {
                try await provider.complete(system: system, user: user, image: nil, jsonSchema: schema, timeout: 20)
            }
            return parse(raw, items: items) ?? fallback(items)
        } catch {
            return fallback(items)
        }
    }
}
