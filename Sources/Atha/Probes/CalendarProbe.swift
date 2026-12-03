import AthaCore
import EventKit
import Foundation

/// Meeting and focus-block signals from the user's calendars. Event titles are matched in memory and
/// never stored; only two booleans leave this type.
final class CalendarProbe: @unchecked Sendable {
    private let store = EKEventStore()
    private var cached: (meeting: Bool, focusBlock: Bool, at: Date)?
    private let lock = NSLock()

    var authorized: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return s == .fullAccess }
        return s == .authorized
    }
    var status: String {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: return "not asked"
        case .denied, .restricted: return "denied"
        default: return authorized ? "granted" : "limited (needs full access)"
        }
    }

    func requestAccess() async -> Bool {
        do {
            if #available(macOS 14.0, *) { return try await store.requestFullAccessToEvents() }
            return try await store.requestAccess(to: .event)
        } catch {
            AthaLog.shared.debug("calendar: access request failed: \(error)")
            return false
        }
    }

    static let focusTitle = #"\b(focus|deep work|heads[- ]?down|no meetings|do not book|maker time|blocked|study)\b"#
    static let meetingLink = #"(zoom\.us|meet\.google\.com|teams\.microsoft\.com|webex\.com|whereby\.com|facetime)"#

    /// Cached for a minute.
    func snapshot(now: Date = Date()) -> (meeting: Bool, focusBlock: Bool) {
        if let c = lock.withLock({ cached }), now.timeIntervalSince(c.at) < 60 { return (c.meeting, c.focusBlock) }
        guard authorized else { return (false, false) }
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-6 * 3600), end: now.addingTimeInterval(60), calendars: nil)
        var meeting = false, focus = false
        for e in store.events(matching: pred) where !e.isAllDay && e.startDate <= now && e.endDate > now {
            let title = e.title ?? ""
            if title.range(of: Self.focusTitle, options: [.regularExpression, .caseInsensitive]) != nil {
                focus = true
                continue
            }
            if e.availability == .free { continue }
            let where_ = [e.location, e.url?.absoluteString, e.notes].compactMap { $0 }.joined(separator: " ")
            if (e.attendees?.count ?? 0) > 0 || where_.range(of: Self.meetingLink, options: [.regularExpression, .caseInsensitive]) != nil {
                meeting = true
            }
        }
        lock.withLock { cached = (meeting, focus, now) }
        return (meeting, focus)
    }
}
