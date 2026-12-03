import Foundation

/// Turns the user's right/wrong marks into few-shot examples for the classifier.
public enum FeedbackExamples {
    public static let limit = 4

    /// Picks up to `limit` reviewed decisions for this notification: same app first, then same focus state,
    /// then recent; corrections (wrong marks) count extra because they carry the most information.
    public static func select(for n: NotificationItem, state: FocusState?, from reviewed: [StoredDecision],
                              now: Date = Date(), limit: Int = limit) -> [StoredDecision] {
        let candidates = reviewed.filter { $0.feedback != nil && $0.notification.id != n.id && $0.decision.source == .classifier }
        func score(_ d: StoredDecision) -> Double {
            var s = 0.0
            if d.notification.app.caseInsensitiveCompare(n.app) == .orderedSame { s += 3 }
            if let state, d.decision.focusState == state { s += 1 }
            if d.feedback == -1 { s += 1.5 }
            let days = max(0, now.timeIntervalSince(d.decidedAt) / 86_400)
            s += 2 * exp(-days / 3) // recent marks matter more; half weight after about two days
            return s
        }
        return candidates.map { ($0, score($0)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.decidedAt > $1.0.decidedAt }
            .prefix(limit).map(\.0)
    }

    /// The importance this person's review implies, so the example reads like the calibration list:
    /// a wrong hold should have reached the threshold, a wrong show should have stayed below it,
    /// and a confirmed decision keeps an importance on the same side of the threshold.
    public static func targetImportance(_ d: StoredDecision) -> Int? {
        guard let mark = d.feedback else { return nil }
        let imp = d.decision.importance ?? 5
        let th = d.decision.threshold ?? 6
        switch (d.decision.action, mark) {
        case (.hold, -1): return min(10, max(th, imp + 1))
        case (.show, -1): return max(0, min(th - 1, imp - 1))
        case (.hold, _): return min(imp, th - 1)
        case (.show, _): return max(imp, th)
        }
    }

    /// The prompt section: the person's own reviews as calibration lines, in the same "-> N" form as the
    /// built-in examples (small models follow numbers far better than prose verdicts).
    public static func promptSection(_ examples: [StoredDecision]) -> String? {
        let lines = examples.compactMap { d -> String? in
            guard let target = targetImportance(d) else { return nil }
            let n = d.notification
            let text = [n.title, n.subtitle, String(n.body.prefix(120))].filter { !$0.isEmpty }.joined(separator: " / ")
            return "- [\(n.app)] \(text) -> \(target)"
        }
        guard !lines.isEmpty else { return nil }
        return (["Calibration from this person's own reviews (these override the general examples for similar notifications):"] + lines)
            .joined(separator: "\n")
    }
}

/// A suggested threshold change. Never applied automatically.
public struct ThresholdSuggestion: Equatable, Sendable, Identifiable {
    public var band: Thresholds.Band
    public var states: [FocusState]
    public var wrongHolds: Int
    public var wrongShows: Int
    public var marks: Int
    public var current: Int
    public var suggested: Int
    public var id: String { band.rawValue }

    public var message: String {
        let where_ = states.map(\.label).joined(separator: "/")
        if suggested < current {
            return "You marked \(wrongHolds) holds wrong in \(where_) (threshold \(current)). Lower it to \(suggested)?"
        }
        return "You marked \(wrongShows) shows wrong in \(where_) (threshold \(current)). Raise it to \(suggested)?"
    }
}

public enum ThresholdAdvisor {
    /// Marks in a band before any suggestion is made.
    public static let minimumMarks = 8
    /// Wrong decisions in one direction needed.
    public static let minimumWrong = 5
    public static let window: TimeInterval = 14 * 86_400

    /// Looks at classifier decisions the user reviewed in the last two weeks, per threshold band.
    /// Suggests one step down when holds are clearly too eager, one step up when shows are.
    public static func suggestions(from reviewed: [StoredDecision], thresholds: Thresholds, now: Date = Date()) -> [ThresholdSuggestion] {
        let recent = reviewed.filter {
            $0.feedback != nil && $0.decision.source == .classifier && $0.decision.thresholdBand != nil
                && now.timeIntervalSince($0.decidedAt) <= window
        }
        return Dictionary(grouping: recent) { $0.decision.thresholdBand! }.compactMap { band, items in
            let wrongHolds = items.filter { $0.feedback == -1 && $0.decision.action == .hold }.count
            let wrongShows = items.filter { $0.feedback == -1 && $0.decision.action == .show }.count
            let current = thresholds.value(for: band)
            let states = Array(Set(items.compactMap(\.decision.focusState))).sorted { $0.rawValue < $1.rawValue }
            guard items.count >= minimumMarks else { return nil }
            if wrongHolds >= minimumWrong, wrongHolds > 2 * wrongShows, current > 0 {
                return ThresholdSuggestion(band: band, states: states, wrongHolds: wrongHolds, wrongShows: wrongShows,
                                           marks: items.count, current: current, suggested: current - 1)
            }
            if wrongShows >= minimumWrong, wrongShows > 2 * wrongHolds, current < 10 {
                return ThresholdSuggestion(band: band, states: states, wrongHolds: wrongHolds, wrongShows: wrongShows,
                                           marks: items.count, current: current, suggested: current + 1)
            }
            return nil
        }
        .sorted { $0.band.rawValue < $1.band.rawValue }
    }
}
