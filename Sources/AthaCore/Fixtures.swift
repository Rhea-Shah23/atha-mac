import Foundation

/// A redacted, serializable copy of one notification's AX subtree, used as a test fixture.
public struct BannerFixture: Codable, Equatable {
    public struct Node: Codable, Equatable {
        public var role: String
        public var subrole: String?
        public var identifier: String?
        public var desc: String?
        public var value: String?
        public var actions: [String]
        public var children: [Node]
    }
    /// What the parser produced on the unredacted original. Tests check the redacted fixture parses the same way.
    public struct Expectation: Codable, Equatable {
        public var parses: Bool
        public var app: String?
        public var hasTitle: Bool
        public var hasSubtitle: Bool
        public var hasBody: Bool
        public var timeSensitive: Bool
        public var hasCloseAction: Bool
    }
    public var capturedAt: String
    public var macOS: String
    /// "live" banner or Notification Center "history" item.
    public var origin: String
    public var note: String
    public var expect: Expectation
    public var node: Node
}

/// Replaces every piece of user content with placeholders while keeping structure:
/// roles, subroles, text-element identifiers, action names, known system labels, and the app name
/// (needed to test source-app parsing). Text values become "<field>-<n>" and the AX description is
/// rebuilt from the same placeholders so it still parses like the original.
public enum FixtureRedactor {
    /// Text identifiers that are part of Notification Center's structure, not content.
    static let structuralIDs: Set<String> = ["title", "subtitle", "body", "header", "AXNotificationListItems", "AXShowHistoryButton",
                                             "widgets-overlay-view"]
    /// System labels that carry no personal content.
    static let knownLabels: Set<String> = ["TIME SENSITIVE", "now", "stacked", "from iPhone", "Notification Center"]

    public static func capture(_ n: AXNode, origin: String, note: String = "", macOS: String = ProcessInfo.processInfo.operatingSystemVersionString,
                               now: Date = Date()) -> BannerFixture {
        let c = BannerScanner.candidate(from: n)
        let item = NotificationParser.parse(c)
        let expect = BannerFixture.Expectation(
            parses: item != nil, app: item?.sourceApp, hasTitle: !(item?.title.isEmpty ?? true),
            hasSubtitle: !(item?.subtitle.isEmpty ?? true), hasBody: !(item?.body.isEmpty ?? true),
            timeSensitive: item?.timeSensitive ?? false, hasCloseAction: c.closeAction != nil)
        let stamp = ISO8601DateFormatter().string(from: now).prefix(10)
        let firstText = [c.labeled["title"], c.labeled["subtitle"], c.labeled["body"]].compactMap { $0 }.first { !$0.isEmpty }
        let prefix = item != nil ? firstText.map { NotificationParser.rawAppPrefix(desc: c.desc, firstText: $0) } : nil
        return BannerFixture(capturedAt: String(stamp), macOS: macOS, origin: origin, note: note, expect: expect,
                             node: redact(n, appName: prefix))
    }

    /// Redacts a notification subtree. `appName` is the raw app prefix of the description, kept verbatim.
    public static func redact(_ root: AXNode, appName: String?) -> BannerFixture.Node {
        var replacements: [String: String] = [:]
        var counters: [String: Int] = [:]
        func placeholder(_ field: String) -> String {
            counters[field, default: 0] += 1
            return "\(field)-\(counters[field]!)"
        }
        // First pass: assign placeholders to every text value.
        func collect(_ n: AXNode) {
            if n.role == "AXStaticText", let v = n.value, !v.isEmpty, replacements[v] == nil, !isKnown(v) {
                replacements[v] = placeholder(n.identifier.flatMap { structuralIDs.contains($0) ? $0 : nil } ?? "text")
            }
            n.children.forEach(collect)
        }
        collect(root)

        func redactText(_ s: String) -> String {
            if isKnown(s) { return s }
            if let r = replacements[s] { return r }
            return scrub(s)
        }

        func redactDesc(_ d: String) -> String {
            var parts: [String] = []
            var rest = d
            if let app = appName, rest.hasPrefix(app) {
                parts.append(app)
                rest = String(rest.dropFirst(app.count))
                if rest.hasPrefix(", ") { rest.removeFirst(2) }
            }
            if !rest.isEmpty {
                // Swap known texts (longest first) for placeholders, then scrub whatever remains.
                var r = rest
                for (orig, ph) in replacements.sorted(by: { $0.key.count > $1.key.count }) {
                    r = r.replacingOccurrences(of: orig, with: "\u{1}\(ph)\u{1}")
                }
                let pieces = r.components(separatedBy: "\u{1}")
                let redacted = pieces.map { piece -> String in
                    if replacements.values.contains(piece) { return piece }
                    // Separators like ", " and known suffixes survive; anything else is scrubbed.
                    return piece.components(separatedBy: ", ").map { isKnown($0) || $0.isEmpty ? $0 : scrub($0) }.joined(separator: ", ")
                }.joined()
                parts.append(redacted)
            }
            return parts.joined(separator: ", ")
        }

        var idCounter = 0
        func convert(_ n: AXNode, depth: Int) -> BannerFixture.Node {
            var id: String? = nil
            if let i = n.identifier, !i.isEmpty {
                if structuralIDs.contains(i) { id = i } else { idCounter += 1; id = "id-\(idCounter)" }
            }
            return BannerFixture.Node(
                role: n.role, subrole: n.subrole, identifier: id,
                desc: n.desc.map { depth == 0 ? redactDesc($0) : ($0.isEmpty ? $0 : redactText($0)) },
                value: n.value.map(redactText),
                actions: n.actions.map { $0.components(separatedBy: "\n").first ?? $0 },
                children: n.children.map { convert($0, depth: depth + 1) })
        }
        return convert(root, depth: 0)
    }

    static func isKnown(_ s: String) -> Bool {
        knownLabels.contains(s) || s.range(of: #"^\d+[smhd] ago$"#, options: .regularExpression) != nil
    }

    /// Anything not recognized: keep only its shape.
    static func scrub(_ s: String) -> String { s.isEmpty ? s : "redacted-\(s.count)" }

    /// Converts a fixture back into an AXNode for the scanner and parser.
    public static func node(_ f: BannerFixture.Node) -> AXNode {
        AXNode(role: f.role, subrole: f.subrole, identifier: f.identifier, desc: f.desc, value: f.value,
               actions: f.actions.map { $0.hasPrefix("Name:") ? $0 + "\nTarget:0x0\nSelector:(null)" : $0 },
               children: f.children.map(node))
    }
}
