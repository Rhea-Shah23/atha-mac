import AppKit
import ApplicationServices

/// Decides whether Safari's front window is a Private Browsing window, through Accessibility.
/// Returns nil when it cannot tell; callers then treat the window as private.
enum SafariPrivacy {
    static func frontWindowIsPrivate() -> Bool? {
        nil // Not yet verified on this Mac: every Safari window is treated as private until it is.
    }
}
