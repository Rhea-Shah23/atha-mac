import Foundation

/// Aggregate numbers for a period. Counts and timings only: no notification content.
public struct StatsSummary: Codable, Equatable, Sendable {
    public var seen = 0
    public var shown = 0
    /// Held in Active mode (banner hidden).
    public var held = 0
    /// Held decisions made in Shadow mode (banner left visible).
    public var wouldHold = 0
    public var markedRight = 0
    public var markedWrong = 0
    public var wrongHolds = 0
    public var wrongShows = 0
    /// Holds (active or shadow) the user marked right / wrong.
    public var holdsMarkedRight = 0
    public var holdsMarkedWrong = 0
    /// Holds actually dismissed in Active mode and not released later.
    public var interruptionsAvoided = 0
    /// Shadow holds: interruptions that Active mode would have avoided.
    public var wouldHaveAvoided = 0
    public var released = 0
    /// Classifier failed or timed out and the banner was shown by default.
    public var fallbacks = 0
    public var dismissFailures = 0
    /// Detection to dismissal for dismissed holds, ms.
    public var dismissalMs: [Int] = []
    /// Detection to decision for everything, ms.
    public var decisionMs: [Int] = []
    public var byState: [String: Int] = [:]
    public var heldByApp: [String: Int] = [:]

    public init() {}

    /// Share of reviewed holds the user agreed with, nil when none were reviewed.
    public var holdAgreement: Double? {
        let n = holdsMarkedRight + holdsMarkedWrong
        return n == 0 ? nil : Double(holdsMarkedRight) / Double(n)
    }
    public var medianDismissalMs: Int? { Self.percentile(dismissalMs, 0.5) }
    public var p90DismissalMs: Int? { Self.percentile(dismissalMs, 0.9) }
    public var medianDecisionMs: Int? { Self.percentile(decisionMs, 0.5) }
    public var p90DecisionMs: Int? { Self.percentile(decisionMs, 0.9) }

    static func percentile(_ xs: [Int], _ p: Double) -> Int? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted()
        return s[min(s.count - 1, Int((Double(s.count - 1) * p).rounded()))]
    }

    public mutating func add(_ d: StoredDecision) {
        seen += 1
        let isHold = d.decision.action == .hold
        if !isHold { shown += 1 } else if d.mode == .active { held += 1 } else { wouldHold += 1 }
        if d.feedback == 1 { markedRight += 1; if isHold { holdsMarkedRight += 1 } }
        if d.feedback == -1 {
            markedWrong += 1
            if isHold { wrongHolds += 1; holdsMarkedWrong += 1 } else { wrongShows += 1 }
        }
        if d.status == .released { released += 1 }
        if isHold && d.mode == .active && d.dismissed == true && d.status != .released { interruptionsAvoided += 1 }
        if isHold && d.mode == .shadow { wouldHaveAvoided += 1 }
        if isHold && d.mode == .active && d.dismissed == false { dismissFailures += 1 }
        if d.decision.source == .fallback { fallbacks += 1 }
        if let t = d.totalMs {
            decisionMs.append(t)
            if isHold && d.dismissed == true { dismissalMs.append(t) }
        }
        byState[d.decision.focusState?.rawValue ?? "UNKNOWN", default: 0] += 1
        if isHold { heldByApp[d.notification.app, default: 0] += 1 }
    }

    public mutating func merge(_ o: StatsSummary) {
        seen += o.seen; shown += o.shown; held += o.held; wouldHold += o.wouldHold
        markedRight += o.markedRight; markedWrong += o.markedWrong; wrongHolds += o.wrongHolds; wrongShows += o.wrongShows
        holdsMarkedRight += o.holdsMarkedRight; holdsMarkedWrong += o.holdsMarkedWrong
        interruptionsAvoided += o.interruptionsAvoided; wouldHaveAvoided += o.wouldHaveAvoided; released += o.released
        fallbacks += o.fallbacks; dismissFailures += o.dismissFailures
        dismissalMs += o.dismissalMs; decisionMs += o.decisionMs
        o.byState.forEach { byState[$0.key, default: 0] += $0.value }
        o.heldByApp.forEach { heldByApp[$0.key, default: 0] += $0.value }
    }
}

public struct DailyStats: Codable, Equatable, Sendable, Identifiable {
    /// "yyyy-MM-dd", local time.
    public var day: String
    public var summary: StatsSummary
    public var id: String { day }
}

public enum StatsBuilder {
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Per-day aggregates from decision rows.
    public static func daily(_ decisions: [StoredDecision], calendar: Calendar = .current) -> [DailyStats] {
        Dictionary(grouping: decisions) { dayKey($0.notification.receivedAt, calendar: calendar) }
            .map { day, rows in
                var s = StatsSummary(); rows.forEach { s.add($0) }
                return DailyStats(day: day, summary: s)
            }
            .sorted { $0.day < $1.day }
    }

    /// Fills in empty days so a week always has seven entries.
    public static func week(ending end: Date, from days: [DailyStats], calendar: Calendar = .current) -> [DailyStats] {
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        return (0..<7).reversed().map { offset in
            let key = dayKey(calendar.date(byAdding: .day, value: -offset, to: end)!, calendar: calendar)
            return byDay[key] ?? DailyStats(day: key, summary: StatsSummary())
        }
    }

    public static func total(_ days: [DailyStats]) -> StatsSummary {
        var t = StatsSummary(); days.forEach { t.merge($0.summary) }; return t
    }

    /// JSON export: daily rows plus totals and derived rates. Counts and timings only.
    public static func exportJSON(_ days: [DailyStats], generatedAt: Date = Date()) throws -> Data {
        let t = total(days)
        let obj: [String: Any] = [
            "generated_at": ISO8601DateFormatter().string(from: generatedAt),
            "days": try days.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) },
            "totals": try JSONSerialization.jsonObject(with: JSONEncoder().encode(t)),
            "derived": [
                "hold_agreement": t.holdAgreement as Any,
                "median_dismissal_ms": t.medianDismissalMs as Any, "p90_dismissal_ms": t.p90DismissalMs as Any,
                "median_decision_ms": t.medianDecisionMs as Any, "p90_decision_ms": t.p90DecisionMs as Any,
            ],
        ]
        return try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
    }
}
