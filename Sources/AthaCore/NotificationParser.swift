import Foundation

public enum NotificationParser {
    /// `osascript -e 'display notification ...'` banners are attributed by macOS to Script Editor.
    /// In developer mode only, Atha treats their title as the app and the subtitle as the title (sender),
    /// so `with title "Slack" subtitle "Priya"` behaves like a Slack message from Priya.
    public static let simulatedSourceApp = "Script Editor"
    static let ignoredLabels: Set<String> = ["TIME SENSITIVE"]

    /// Returns nil when the banner has no readable text: the caller logs it and leaves it alone (SHOW).
    public static func parse(_ c: BannerCandidate, now: Date = Date(), remapSimulated: Bool = false) -> NotificationItem? {
        var title = c.labeled["title"] ?? ""
        var subtitle = c.labeled["subtitle"] ?? ""
        var body = c.labeled["body"] ?? ""

        // Fallback for banners without identifiers on their text elements.
        if title.isEmpty && subtitle.isEmpty && body.isEmpty {
            let texts = c.unlabeled.filter { !ignoredLabels.contains($0.uppercased()) && !looksLikeTimestamp($0) }
            switch texts.count {
            case 0: break
            case 1: body = texts[0]
            case 2: title = texts[0]; body = texts[1]
            default: title = texts[0]; subtitle = texts[1]; body = texts[2...].joined(separator: " ")
            }
        }
        guard !(title.isEmpty && subtitle.isEmpty && body.isEmpty) else { return nil }

        let source = sourceApp(desc: c.desc, firstText: [title, subtitle, body].first { !$0.isEmpty }!)
        let timeSensitive = c.labeled["header"]?.uppercased() == "TIME SENSITIVE"
            || c.unlabeled.contains { $0.uppercased() == "TIME SENSITIVE" }

        var item = NotificationItem(receivedAt: now, sourceApp: source, app: source, title: title,
                                    subtitle: subtitle, body: body, timeSensitive: timeSensitive,
                                    bannerID: c.bannerID)
        if remapSimulated, source == simulatedSourceApp, !title.isEmpty {
            item.app = title
            item.title = subtitle
            item.subtitle = ""
        }
        return item
    }

    /// The AX description is "<App>, <title>, <subtitle>, <body>[, stacked][, from iPhone]".
    /// App names can contain commas, so locate the first text rather than splitting.
    static func sourceApp(desc: String, firstText: String) -> String {
        if let r = desc.range(of: ", " + firstText) {
            let app = String(desc[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            if !app.isEmpty { return app }
        }
        let first = desc.components(separatedBy: ", ").first?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? "Unknown" : first
    }

    static func looksLikeTimestamp(_ s: String) -> Bool {
        s == "now" || s.range(of: #"^\d+[smhd] ago$"#, options: .regularExpression) != nil
    }
}
