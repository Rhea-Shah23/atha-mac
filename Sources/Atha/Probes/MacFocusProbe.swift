import AthaCore
import Foundation
import Intents

/// macOS Focus status through INFocusStatusCenter. Apple only reports whether a Focus is on (not which),
/// and only after the user allows it. nil means unavailable.
final class MacFocusProbe: @unchecked Sendable {
    var authorization: INFocusStatusAuthorizationStatus { INFocusStatusCenter.default.authorizationStatus }

    var status: String {
        switch authorization {
        case .authorized: return "granted"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "not asked"
        @unknown default: return "unknown"
        }
    }

    func requestAccess() async -> Bool {
        await withCheckedContinuation { cont in
            INFocusStatusCenter.default.requestAuthorization { s in cont.resume(returning: s == .authorized) }
        }
    }

    func isFocused() -> Bool? {
        guard authorization == .authorized else { return nil }
        return INFocusStatusCenter.default.focusStatus.isFocused
    }
}
