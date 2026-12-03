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
                                    bannerID: c.bannerID, fromIPhone: c.desc.hasSuffix(", from iPhone"))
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
        let app = clean(rawAppPrefix(desc: desc, firstText: firstText))
        return app.isEmpty ? "Unknown" : app
    }

    /// The app part of the description exactly as written (invisible marks included).
    static func rawAppPrefix(desc: String, firstText: String) -> String {
        if let r = desc.range(of: ", " + firstText), r.lowerBound > desc.startIndex {
            return String(desc[..<r.lowerBound])
        }
        return desc.components(separatedBy: ", ").first ?? ""
    }

    /// Invisible direction marks show up in some app names (WhatsApp is "\u{200E}WhatsApp" on macOS 26).
    static let invisibles = CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}\u{FEFF}")
    static func clean(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { !invisibles.contains($0) })).trimmingCharacters(in: .whitespaces)
    }

    static func looksLikeTimestamp(_ s: String) -> Bool {
        s == "now" || s.range(of: #"^\d+[smhd] ago$"#, options: .regularExpression) != nil
    }
}
