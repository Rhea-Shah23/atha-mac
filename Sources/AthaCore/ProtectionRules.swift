import Foundation

/// Notifications Atha never holds by default. Each category can be switched off and its app list edited.
/// These run before everything else except pause, so they also beat the presenting fast path.
public struct ProtectionSettings: Codable, Equatable, Sendable {
    public var calendarSoon = true
    public var calendarApps = ["Calendar", "Fantastical", "Notion Calendar", "Cron", "Google Calendar",
                               "Microsoft Outlook", "Outlook", "BusyCal", "Amie", "Reminders"]
    public var calls = true
    public var callApps = ["FaceTime", "Phone"]
    public var securityCodes = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ProtectionSettings()
        calendarSoon = (try? c.decodeIfPresent(Bool.self, forKey: .calendarSoon)) ?? d.calendarSoon
        calendarApps = (try? c.decodeIfPresent([String].self, forKey: .calendarApps)) ?? d.calendarApps
        calls = (try? c.decodeIfPresent(Bool.self, forKey: .calls)) ?? d.calls
        callApps = (try? c.decodeIfPresent([String].self, forKey: .callApps)) ?? d.callApps
        securityCodes = (try? c.decodeIfPresent(Bool.self, forKey: .securityCodes)) ?? d.securityCodes
    }
}

public enum ProtectionRules {
    /// Returns the reason when the notification is protected from holding.
    public static func protectedReason(_ n: NotificationItem, _ s: ProtectionSettings) -> String? {
        if s.securityCodes, let why = securityReason(n) { return "Protected: \(why)" }
        if s.calls, isCall(n, apps: s.callApps) { return "Protected: phone or FaceTime call" }
        if s.calendarSoon, isCalendarSoon(n, apps: s.calendarApps) { return "Protected: calendar event starting soon" }
        return nil
    }

    static func appMatches(_ n: NotificationItem, _ apps: [String]) -> Bool {
        apps.contains { a in
            let a = a.trimmingCharacters(in: .whitespaces)
            return !a.isEmpty && (n.app.caseInsensitiveCompare(a) == .orderedSame || n.sourceApp.caseInsensitiveCompare(a) == .orderedSame)
        }
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: security and 2FA

    static let codeWords = #"\b(code|passcode|pass code|verification|verify|one[- ]time|otp|2fa|two[- ]factor|security|sign[- ]?in|log[- ]?in|authenticat\w*|confirm\w*)\b"#
    /// 4-8 digits, optionally split by a space or dash, optionally prefixed like "G-123456".
    /// Sentence punctuation may follow ("is 482913."), but not more digits, decimals, times or percentages.
    static let codeToken = #"(?<![\d.,:/$#])(?:[A-Z]{1,3}-)?\d{3,4}[- ]?\d{1,4}(?!\d|[.,:/]\d|\s?%)"#
    static let alertPhrases = #"(new sign[- ]?in|new login|suspicious|unusual (activity|sign)|password (was |has been )?(changed|reset)|security alert|account (locked|compromised)|new device (signed|logged)|someone (tried|is trying) to)"#

    static func securityReason(_ n: NotificationItem) -> String? {
        let text = n.searchableText
        if matches(codeWords, text), let r = text.range(of: codeToken, options: .regularExpression) {
            let digits = text[r].filter(\.isNumber).count
            if (4...8).contains(digits) { return "security or verification code" }
        }
        if matches(alertPhrases, text) { return "security alert" }
        return nil
    }

    // MARK: calls

    static func isCall(_ n: NotificationItem, apps: [String]) -> Bool {
        let text = n.searchableText
        if matches(#"\b(incoming (voice |video |facetime |audio )?call|is calling( you)?|wants to facetime|calling you)\b"#, text) { return true }
        return appMatches(n, apps) && !matches(#"\bmissed\b"#, text)
    }

    // MARK: calendar

    static func isCalendarSoon(_ n: NotificationItem, apps: [String]) -> Bool {
        guard appMatches(n, apps) else { return false }
        let text = n.searchableText
        // Invitations and changes are not "starting soon".
        if matches(#"\b(invitation|invited|invites you|accepted|declined|tentative|updated|cancel+ed|moved|tomorrow|next week)\b"#, text) {
            return false
        }
        if n.timeSensitive { return true }
        let soon = #"\b(now|starting|starts|begins|in \d{1,2} ?(m|min|mins|minute|minutes|h|hr|hour)s?)\b"#
        let timeRange = #"\d{1,2}(:\d{2})?\s?(am|pm)?\s?[–-]\s?\d{1,2}(:\d{2})?\s?(am|pm)?"#
        let atTime = #"\b(at |@)?\d{1,2}:\d{2}\s?(am|pm)?\b"#
        return matches(soon, text) || matches(timeRange, text) || matches(atTime, text)
    }
}
