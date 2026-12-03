import AppKit
import AthaCore
import Foundation
import Security

/// Developer mode exposes the simulate/pretend tools and the Script Editor remapping used for demos.
/// Off by default. Turn on with `defaults write com.atha.mac developerMode -bool true` or `scripts/build.sh --dev`.
enum DevMode {
    static var isOn: Bool {
        UserDefaults.standard.bool(forKey: "developerMode") || ProcessInfo.processInfo.environment["ATHA_DEV"] == "1"
    }
}

/// Anthropic API key in the login Keychain, with ANTHROPIC_API_KEY as a development fallback.
enum Keychain {
    static let service = "com.atha.mac"
    static let account = "anthropic-api-key"

    static func anthropicKey() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
           let s = String(data: d, encoding: .utf8), !s.isEmpty { return s }
        let env = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        return env?.isEmpty == false ? env : nil
    }

    static var hasStoredKey: Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func setAnthropicKey(_ key: String?) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let key, !key.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(key.utf8)
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// Developer mode only. Fires real banners through osascript so the whole path (banner -> AX -> decision -> dismissal) runs.
/// macOS attributes these to Script Editor; NotificationParser maps title -> app and subtitle -> sender.
enum Simulator {
    struct Scenario: Identifiable {
        let id: String
        let label: String
        let app: String
        let sender: String
        let body: String
    }

    static let lowImportance = [
        Scenario(id: "promo", label: "Low importance: social like", app: "Instagram", sender: "",
                 body: "jordan.k and 12 others liked your photo"),
        Scenario(id: "newsletter", label: "Low importance: newsletter", app: "Mail", sender: "Medium Daily Digest",
                 body: "Top stories for you: 7 productivity tips you haven't tried"),
        Scenario(id: "sale", label: "Low importance: promotion", app: "Shopping", sender: "",
                 body: "Flash sale! 30% off sneakers ends tonight"),
    ]
    static let urgent = Scenario(id: "urgent", label: "Urgent keyword (always shows)", app: "PagerDuty", sender: "On-call",
                                 body: "URGENT: checkout API error rate above 5%")
    static let normalDM = Scenario(id: "dm", label: "Direct message (LLM decides)", app: "Slack", sender: "Priya",
                                   body: "Quarterly numbers are due today")
    static func vip(_ name: String) -> Scenario {
        Scenario(id: "vip", label: "VIP sender: \(name)", app: "Slack", sender: name, body: "Can you join the call in 5?")
    }

    static func fire(_ s: Scenario) {
        func esc(_ t: String) -> String { t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        var script = "display notification \"\(esc(s.body))\" with title \"\(esc(s.app))\""
        if !s.sender.isEmpty { script += " subtitle \"\(esc(s.sender))\"" }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        do { try p.run() } catch { AthaLog.shared.debug("simulate: osascript failed: \(error)") }
        AthaLog.shared.debug("simulate: fired \(s.id) (\(s.app) / \(s.sender) / \(s.body))")
    }

    /// Spaced out because Notification Center only shows the newest of rapid same-app banners (spike finding).
    static func fireSequence(_ list: [Scenario], spacing: TimeInterval = 2.0) {
        for (i, s) in list.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + spacing * Double(i)) { fire(s) }
        }
    }
}
