import AppKit
import AthaCore
import ServiceManagement

/// Launch at login and relaunch after a crash, through a launchd agent registered with SMAppService
/// (Contents/Library/LaunchAgents/com.atha.mac.agent.plist, KeepAlive on unsuccessful exit).
enum LoginItem {
    static let label = "com.atha.mac.agent"
    static var service: SMAppService { .agent(plistName: "\(label).plist") }

    static var statusText: String {
        switch service.status {
        case .enabled: return "on"
        case .requiresApproval: return "needs approval in System Settings > General > Login Items"
        case .notRegistered: return "off"
        case .notFound: return "not found (rebuild with scripts/build.sh)"
        @unknown default: return "unknown"
        }
    }
    static var isEnabled: Bool { service.status == .enabled || service.status == .requiresApproval }

    static func setEnabled(_ on: Bool) {
        do {
            if on { try service.register() } else { try service.unregister() }
            AthaLog.shared.debug("login item: \(on ? "registered" : "unregistered"), status \(statusText)")
        } catch {
            AthaLog.shared.debug("login item: \(on ? "register" : "unregister") failed: \(error)")
        }
        if on, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    /// One Atha at a time. An instance started by launchd takes over from a hand-launched one (so it can be
    /// relaunched after a crash); a hand-launched one defers to a launchd one.
    /// launchd sets XPC_SERVICE_NAME to the job label for agent processes. (The parent pid is 1 for any app
    /// opened by LaunchServices too, so it cannot tell them apart.)
    static var launchedByAgent: Bool { ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label }

    static func enforceSingleInstance() {
        // Opened by hand while the login item is on: hand over to launchd so crash relaunch covers this run too.
        if !launchedByAgent, service.status == .enabled {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["kickstart", "gui/\(getuid())/\(label)"]
            if (try? p.run()) != nil {
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    AthaLog.shared.debug("startup: opened by hand; handed over to launchd")
                    exit(0)
                }
            }
        }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: "com.atha.mac").filter { $0.processIdentifier != me }
        guard !others.isEmpty else { return }
        if launchedByAgent {
            AthaLog.shared.debug("startup: launched by launchd; taking over from pid \(others.map(\.processIdentifier))")
            others.forEach { $0.terminate() }
        } else {
            AthaLog.shared.debug("startup: Atha is already running (pid \(others[0].processIdentifier)); exiting")
            others[0].activate()
            exit(0)
        }
    }
}
