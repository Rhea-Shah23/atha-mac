import Foundation

/// A plain snapshot of one Accessibility element. The app target builds these from AXUIElements so that
/// all banner-finding and parsing logic lives here, free of AX calls, and is unit-testable with fixtures.
public struct AXNode {
    public var role: String
    public var subrole: String?
    public var identifier: String?
    public var title: String?
    public var desc: String?
    public var value: String?
    public var actions: [String]
    public var children: [AXNode]
    /// The live AXUIElement this node came from (nil in tests). Used only for dismissal.
    public var ref: AnyObject?

    public init(role: String, subrole: String? = nil, identifier: String? = nil, title: String? = nil,
                desc: String? = nil, value: String? = nil, actions: [String] = [], children: [AXNode] = [],
                ref: AnyObject? = nil) {
        self.role = role; self.subrole = subrole; self.identifier = identifier; self.title = title
        self.desc = desc; self.value = value; self.actions = actions; self.children = children; self.ref = ref
    }

    public var isNotification: Bool { subrole?.hasPrefix(BannerScanner.notificationSubrolePrefix) ?? false }

    func first(where pred: (AXNode) -> Bool) -> AXNode? {
        if pred(self) { return self }
        for c in children { if let f = c.first(where: pred) { return f } }
        return nil
    }
}

/// What the scanner found on one look at Notification Center.
public struct BannerCandidate {
    public var bannerID: String
    public var subrole: String
    public var desc: String
    /// Static texts keyed by AXIdentifier ("header", "title", "subtitle", "body"), plus unlabeled ones in order.
    public var labeled: [String: String]
    public var unlabeled: [String]
    public var closeAction: String?
    public var ref: AnyObject?

    public init(bannerID: String, subrole: String, desc: String, labeled: [String: String], unlabeled: [String],
                closeAction: String?, ref: AnyObject? = nil) {
        self.bannerID = bannerID; self.subrole = subrole; self.desc = desc; self.labeled = labeled
        self.unlabeled = unlabeled; self.closeAction = closeAction; self.ref = ref
    }
}

public enum ScanResult {
    /// The user has the Notification Center panel open. Its list holds history, not fresh banners:
    /// Atha must not touch it. The ids are recorded as seen so they are not processed when it closes.
    case panelOpen(seenIDs: [String])
    case banners([BannerCandidate])
}

public enum BannerScanner {
    public static let notificationSubrolePrefix = "AXNotificationCenter"
    /// Present only in the open Notification Center panel (found in the Step 0 spike on macOS 26.6).
    static let panelMarkers: Set<String> = ["AXNotificationListItems", "AXShowHistoryButton"]

    public static func scan(windows: [AXNode]) -> ScanResult {
        var found: [AXNode] = []
        var panel = false
        func walk(_ n: AXNode) {
            if let id = n.identifier, panelMarkers.contains(id) { panel = true }
            if n.isNotification { found.append(n); return } // don't descend into a banner here
            if n.subrole == "AXOpaqueProviderGrid" { return } // desktop widgets: never notifications
            n.children.forEach(walk)
        }
        windows.forEach(walk)
        let candidates = found.map(candidate(from:))
        return panel ? .panelOpen(seenIDs: candidates.map(\.bannerID)) : .banners(candidates)
    }

    static func candidate(from n: AXNode) -> BannerCandidate {
        var labeled: [String: String] = [:]
        var unlabeled: [String] = []
        func collect(_ c: AXNode) {
            if c.role == "AXStaticText", let v = c.value, !v.isEmpty {
                if let id = c.identifier, !id.isEmpty, labeled[id] == nil { labeled[id] = v } else { unlabeled.append(v) }
            }
            c.children.forEach(collect)
        }
        n.children.forEach(collect)
        let close = n.actions.first { $0.hasPrefix("Name:Close") } ?? n.actions.first { $0.lowercased().contains("close") }
        let desc = n.desc ?? ""
        let id = (n.identifier?.isEmpty == false) ? n.identifier! : "desc:" + desc
        return BannerCandidate(bannerID: id, subrole: n.subrole ?? "", desc: desc, labeled: labeled,
                               unlabeled: unlabeled, closeAction: close, ref: n.ref)
    }
}
