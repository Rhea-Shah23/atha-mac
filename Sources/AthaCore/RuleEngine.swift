import Foundation

/// Always-show rules. A match bypasses every other stage, including the presenting fast path.
public struct RuleEngine: Sendable {
    public var vipSenders: [String]
    public var keywords: [String]

    public init(vipSenders: [String], keywords: [String]) {
        self.vipSenders = vipSenders.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        self.keywords = keywords.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Returns the reason string when an always-show rule matches.
    public func alwaysShowReason(for n: NotificationItem) -> String? {
        let text = n.searchableText
        if let vip = vipSenders.first(where: { Self.matches($0, in: text) }) { return "VIP match: \(vip)" }
        if let kw = keywords.first(where: { Self.matches($0, in: text) }) { return "Keyword match: \(kw)" }
        return nil
    }

    /// Case-insensitive, whole-word match ("urgent" matches "URGENT:" but not "insurgent").
    /// Word boundaries are only enforced where the term itself starts/ends with a word character,
    /// so terms like "on-call" or "@dana" still work.
    static func matches(_ term: String, in text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: term)
        let isWordChar: (Character?) -> Bool = { c in c.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false }
        let lead = isWordChar(term.first) ? #"(?<![\p{L}\p{N}_])"# : ""
        let trail = isWordChar(term.last) ? #"(?![\p{L}\p{N}_])"# : ""
        return text.range(of: lead + escaped + trail, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
