import Foundation

/// Editable activity settings: app and domain category maps, and which probes are on.
public struct ActivitySettings: Codable, Equatable, Sendable {
    /// Bundle id -> category. Anything not listed is neutral (browsers defer to their tab).
    public var appCategories: [String: ActivityCategory] = ActivitySettings.defaultAppCategories
    /// Hosts (and their subdomains) that count as focus. "*.edu" matches any .edu host.
    public var focusDomains: [String] = ["github.com", "localhost", "docs.google.com", "arxiv.org", "stackoverflow.com",
                                         "overleaf.com", "notion.so", "linear.app", "*.edu"]
    public var leisureDomains: [String] = ["youtube.com", "reddit.com", "x.com", "instagram.com", "tiktok.com",
                                           "netflix.com", "twitch.tv"]
    /// Read the active tab's domain in supported browsers (needs Automation permission per browser).
    public var browserTabs = true
    /// Ask the active classifier provider to label unknown domains (domain + page title, never stored).
    public var labelUnknownDomains = true
    /// Read calendar events for meetings and focus blocks (needs Calendar permission).
    public var calendar = true

    public static let defaultAppCategories: [String: ActivityCategory] = [
        // Focus
        "com.microsoft.VSCode": .focus, "com.todesktop.230313mzl4w4u92": .focus /* Cursor */, "com.apple.dt.Xcode": .focus,
        "com.apple.Terminal": .focus, "com.googlecode.iterm2": .focus, "dev.warp.Warp-Stable": .focus,
        "org.jupyter.jupyterlab-desktop": .focus, "md.obsidian": .focus, "notion.id": .focus, "com.apple.Preview": .focus,
        "org.zotero.zotero": .focus,
        // Communicating
        "com.tinyspeck.slackmacgap": .communicating, "com.apple.MobileSMS": .communicating, "com.apple.mail": .communicating,
        "com.hnc.Discord": .communicating,
        // Leisure
        "com.netflix.Netflix": .leisure, "com.valvesoftware.steam": .leisure, "com.spotify.client": .leisure,
    ]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ActivitySettings()
        appCategories = (try? c.decodeIfPresent([String: ActivityCategory].self, forKey: .appCategories)) ?? d.appCategories
        focusDomains = (try? c.decodeIfPresent([String].self, forKey: .focusDomains)) ?? d.focusDomains
        leisureDomains = (try? c.decodeIfPresent([String].self, forKey: .leisureDomains)) ?? d.leisureDomains
        browserTabs = (try? c.decodeIfPresent(Bool.self, forKey: .browserTabs)) ?? d.browserTabs
        labelUnknownDomains = (try? c.decodeIfPresent(Bool.self, forKey: .labelUnknownDomains)) ?? d.labelUnknownDomains
        calendar = (try? c.decodeIfPresent(Bool.self, forKey: .calendar)) ?? d.calendar
    }
}

public enum Categorizer {
    public static func appCategory(_ bundleID: String?, _ s: ActivitySettings) -> ActivityCategory {
        bundleID.flatMap { s.appCategories[$0] } ?? .neutral
    }

    /// Reduces a tab URL to its host and nothing else. Returns nil for private windows and for anything
    /// that is not a web page (file:, about:, chrome:, data:...). This is the only place a URL is handled;
    /// the URL itself is never stored, logged or passed on.
    public static func domain(fromURL url: String, privateWindow: Bool) -> String? {
        guard !privateWindow,
              let comps = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = comps.host?.lowercased(), !host.isEmpty
        else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if host.hasSuffix(".") { host.removeLast() }
        return host
    }

    /// Category from the user's lists, or nil when the domain is unknown.
    public static func listedCategory(_ domain: String, _ s: ActivitySettings) -> ActivityCategory? {
        if s.focusDomains.contains(where: { matches(domain, $0) }) { return .focus }
        if s.leisureDomains.contains(where: { matches(domain, $0) }) { return .leisure }
        return nil
    }

    /// "github.com" matches github.com and gist.github.com; "*.edu" matches any .edu host.
    public static func matches(_ host: String, _ pattern: String) -> Bool {
        var p = pattern.trimmingCharacters(in: .whitespaces).lowercased()
        guard !p.isEmpty else { return false }
        if p.hasPrefix("*.") { p.removeFirst(2) }
        if p.hasPrefix("www.") { p.removeFirst(4) }
        return host == p || host.hasSuffix("." + p)
    }
}

/// Labels for domains not in the user's lists, from the classifier provider. Cached per domain for 30 days
/// in the store; only the domain and its label are kept.
public final class DomainLabeler: @unchecked Sendable {
    public static let cacheDays = 30
    private let store: Store?
    private let lock = NSLock()
    private var memory: [String: (ActivityCategory, Date)] = [:]
    private var inFlight: Set<String> = []
    private var failedUntil: [String: Date] = [:]

    public init(store: Store?) {
        self.store = store
        if let rows = try? store?.domainLabels() {
            for r in rows { memory[r.domain] = (r.label, r.labeledAt) }
        }
    }

    /// Cached label, or nil if unknown or expired.
    public func cached(_ domain: String, now: Date = Date()) -> ActivityCategory? {
        lock.withLock {
            guard let (label, at) = memory[domain], now.timeIntervalSince(at) < Double(Self.cacheDays) * 86_400 else { return nil }
            return label
        }
    }

    /// Asks the provider once per domain (one request at a time). `title` is used for this request only.
    public func labelIfNeeded(domain: String, title: String?, provider: ClassifierProvider?, now: Date = Date()) {
        guard let provider else { return }
        let shouldStart: Bool = lock.withLock {
            if memory[domain].map({ now.timeIntervalSince($0.1) < Double(Self.cacheDays) * 86_400 }) == true { return false }
            if let until = failedUntil[domain], until > now { return false }
            if !inFlight.isEmpty { return false }
            inFlight.insert(domain)
            return true
        }
        guard shouldStart else { return }
        let user = "Domain: \(domain)\nPage title: \(title?.prefix(120) ?? "(none)")"
        Task.detached { [weak self] in
            let label: ActivityCategory?
            do {
                let raw = try await withTimeout(10) {
                    try await provider.complete(system: Self.system, user: user, image: nil, jsonSchema: Self.schema, timeout: 10)
                }
                label = Self.parse(raw)
            } catch {
                label = nil
            }
            self?.finish(domain: domain, label: label)
        }
    }

    private func finish(domain: String, label: ActivityCategory?) {
        let now = Date()
        lock.withLock {
            inFlight.remove(domain)
            if let label { memory[domain] = (label, now) } else { failedUntil[domain] = now.addingTimeInterval(3600) }
        }
        if let label {
            try? store?.setDomainLabel(domain, label, at: now)
            AthaLog.shared.debug("domains: labeled a domain as \(label.rawValue)")
        }
    }

    static let system = """
    Classify a website by what visiting it usually means for someone trying to get work done.
    "focus": work, study, research, documentation, coding, writing, productivity tools.
    "leisure": entertainment, video, social feeds, shopping, games, sports, celebrity or general news browsing.
    "neutral": anything else (search engines, banking, maps, email webmail, unclear).
    Reply with ONLY a JSON object: {"label": "focus" | "leisure" | "neutral"}
    """
    static let schema: [String: Any] = [
        "type": "object",
        "properties": ["label": ["type": "string", "enum": ["focus", "leisure", "neutral"]]],
        "required": ["label"],
    ]

    static func parse(_ raw: String) -> ActivityCategory? {
        let text = ClassifierOutputParser.stripCodeFence(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let l = obj["label"] as? String, let c = ActivityCategory(rawValue: l.lowercased()),
              c != .communicating else { return nil }
        return c
    }
}
