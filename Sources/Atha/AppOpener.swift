import AppKit
import AthaCore
@preconcurrency import UserNotifications

/// Finds and opens an app by the name shown on its banner.
enum AppOpener {
    /// For notifications forwarded from the iPhone, the nearest thing to "the original app".
    static func openIPhoneMirroring() -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ScreenContinuity") else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    static func open(appNamed name: String) -> Bool {
        let ws = NSWorkspace.shared
        if let running = ws.runningApplications.first(where: { $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame }),
           let url = running.bundleURL {
            ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for dir in ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", "\(home)/Applications"] {
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).app")
            if FileManager.default.fileExists(atPath: url.path) {
                ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return true
            }
        }
        return false
    }
}

/// Handles clicks on Atha's own notifications (digest deliveries open the digest).
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    var onOpenDigest: (() -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.content.categoryIdentifier == "digest" {
            DispatchQueue.main.async { self.onOpenDigest?() }
        }
        completionHandler()
    }
}
