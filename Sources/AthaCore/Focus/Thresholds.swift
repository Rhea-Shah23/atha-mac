import Foundation

/// Importance needed to SHOW, rising with focus. All values are editable in Settings.
public struct Thresholds: Codable, Equatable, Sendable {
    public enum Band: String, Codable, CaseIterable, Sendable {
        case low, mid, high, meeting, leisure
        public var label: String {
            switch self {
            case .low: return "Score below the low cutoff"
            case .mid: return "Score in the middle"
            case .high: return "Score above the high cutoff"
            case .meeting: return "Meeting or presenting"
            case .leisure: return "Leisure or idle"
            }
        }
    }

    public var lowScoreBelow = 0.3
    public var highScoreAbove = 0.7
    public var low = 3
    public var mid = 6
    public var high = 8
    public var meeting = 9
    /// Leisure and idle show nearly everything; this only keeps out obvious junk (importance 0-2).
    public var leisure = 3

    public init() {}

    public func value(for band: Band) -> Int {
        switch band { case .low: return low; case .mid: return mid; case .high: return high; case .meeting: return meeting; case .leisure: return leisure }
    }

    public mutating func set(_ band: Band, _ v: Int) {
        let v = min(10, max(0, v))
        switch band { case .low: low = v; case .mid: mid = v; case .high: high = v; case .meeting: meeting = v; case .leisure: leisure = v }
    }

    /// The band for a state and score. With no estimate yet, the middle band is used.
    public func band(state: FocusState?, score: Double?) -> Band {
        switch state {
        case .meetingOrPresenting: return .meeting
        case .leisure, .idle: return .leisure
        default:
            guard let score else { return .mid }
            if score < lowScoreBelow { return .low }
            if score > highScoreAbove { return .high }
            return .mid
        }
    }

    public func threshold(state: FocusState?, score: Double?) -> (value: Int, band: Band) {
        let b = band(state: state, score: score)
        return (value(for: b), b)
    }
}
