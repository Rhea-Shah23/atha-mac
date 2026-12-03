import Foundation

/// A problem the user must see in the menu bar instead of Atha failing silently.
public struct HealthIssue: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case accessibility, notificationCenterUnreadable, dismissFailing, unknownFormat }
    public var kind: Kind
    public var title: String
    public var detail: String
    public var id: String { kind.rawValue }
}

/// Turns raw events (permission checks, AX read results, dismiss results, parse failures) into issues.
public struct HealthTracker: Sendable {
    public var accessibilityGranted = true
    /// When reading Notification Center first started failing, nil while reads succeed.
    public var readFailingSince: Date?
    public var consecutiveDismissFailures = 0
    public var unrecognized: [Date] = []

    /// Reads have to fail this long before it is reported (Notification Center restarts briefly on its own).
    public static let readGrace: TimeInterval = 15
    public static let dismissFailureLimit = 2
    public static let unknownFormatWindow: TimeInterval = 3600
    public static let unknownFormatLimit = 2

    public init() {}

    public mutating func recordRead(ok: Bool, at now: Date = Date()) {
        if ok { readFailingSince = nil } else if readFailingSince == nil { readFailingSince = now }
    }

    public mutating func recordDismiss(success: Bool) {
        consecutiveDismissFailures = success ? 0 : consecutiveDismissFailures + 1
    }

    public mutating func recordUnrecognized(at now: Date = Date()) {
        unrecognized.append(now)
        unrecognized.removeAll { now.timeIntervalSince($0) > Self.unknownFormatWindow }
    }

    public mutating func clearUnrecognized() { unrecognized.removeAll() }

    public func issues(now: Date = Date()) -> [HealthIssue] {
        var out: [HealthIssue] = []
        if !accessibilityGranted {
            out.append(HealthIssue(kind: .accessibility, title: "Accessibility permission is off",
                                   detail: "Atha cannot read or hide any banners. Everything is shown."))
            return out
        }
        if let since = readFailingSince, now.timeIntervalSince(since) >= Self.readGrace {
            out.append(HealthIssue(kind: .notificationCenterUnreadable, title: "Can't read Notification Center",
                                   detail: "Banners are not being checked. Everything is shown."))
        }
        if consecutiveDismissFailures >= Self.dismissFailureLimit {
            out.append(HealthIssue(kind: .dismissFailing, title: "Can't hide banners",
                                   detail: "The last \(consecutiveDismissFailures) held banners could not be closed. Notification Center may have changed."))
        }
        let recent = unrecognized.filter { now.timeIntervalSince($0) <= Self.unknownFormatWindow }
        if recent.count >= Self.unknownFormatLimit {
            out.append(HealthIssue(kind: .unknownFormat, title: "Unrecognized banner format",
                                   detail: "\(recent.count) banners in the last hour could not be read and were shown. Notification Center may have changed."))
        }
        return out
    }
}
