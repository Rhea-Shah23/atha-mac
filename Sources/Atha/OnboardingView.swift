import AppKit
import AthaCore
import SwiftUI
@preconcurrency import UserNotifications

/// One permission or setup step, with its live status.
struct SetupItem: Identifiable, Equatable {
    enum Status: Equatable { case ok, missing, optional, unavailable }
    let id: String
    let title: String
    let why: String
    let status: Status
    let detail: String
    let required: Bool
}

/// Checks everything Atha needs. Run on every launch; the onboarding window shows the result.
@MainActor
final class SetupChecker: ObservableObject {
    @Published private(set) var items: [SetupItem] = []
    @Published private(set) var revoked: [String] = []
    private weak var model: AppModel?
    private var timer: Timer?
    static let grantedKey = "setup.granted"
    static let doneKey = "setup.onboardingDone"

    init(model: AppModel) { self.model = model }

    var needsAttention: Bool {
        !UserDefaults.standard.bool(forKey: Self.doneKey) || items.contains { $0.required && $0.status == .missing } || !revoked.isEmpty
    }

    func refresh() async {
        guard let model else { return }
        let notif = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        let browsers = BrowserProbe.supported.values.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
            .sorted { $0.name < $1.name }
        let probe = model.sampler.browser
        probe.invalidatePermissionCache()
        var browserItems: [SetupItem] = []
        for b in browsers {
            let p = await Task.detached { probe.permission(b.bundleID, ask: false) }.value
            let (status, detail): (SetupItem.Status, String) = switch p {
            case .granted: (.ok, "allowed")
            case .denied: (.optional, "declined (fine if you don't use \(b.name))")
            case .notRunning: (.optional, "open \(b.name) to check")
            default: (.optional, "not asked yet")
            }
            browserItems.append(SetupItem(id: "browser:\(b.bundleID)", title: "\(b.name) tab domain", why: "Tells focused work from leisure in \(b.name). Only the domain is used; private windows are ignored.",
                                          status: status, detail: detail, required: false))
        }
        let ollama = await model.ollamaCheck()
        var list: [SetupItem] = [
            SetupItem(id: "accessibility", title: "Accessibility", why: "Required: reads and hides notification banners.",
                      status: AXIsProcessTrusted() ? .ok : .missing, detail: AXIsProcessTrusted() ? "granted" : "not granted", required: true),
            SetupItem(id: "notifications", title: "Notifications", why: "Delivers the digest and released notifications.",
                      status: notif == .authorized ? .ok : .optional, detail: notif == .authorized ? "allowed" : notif == .denied ? "declined" : "not asked yet", required: false),
            SetupItem(id: "calendar", title: "Calendar", why: "Detects meetings and focus blocks. Event details are never stored.",
                      status: model.sampler.calendar.authorized ? .ok : .optional, detail: model.sampler.calendar.status, required: false),
            SetupItem(id: "focus", title: "macOS Focus status", why: "Notifications your Focus lets through are always shown.",
                      status: model.sampler.macFocus.authorization == .authorized ? .ok : .optional, detail: model.sampler.macFocus.status, required: false),
        ] + browserItems
        if model.settings.screenshotsEnabled {
            list.append(SetupItem(id: "screen", title: "Screen Recording", why: "Only for the optional screenshot context.",
                                  status: ContextDetector.screenRecordingGranted ? .ok : .missing, detail: ContextDetector.screenRecordingGranted ? "granted" : "not granted", required: true))
        }
        list.append(SetupItem(id: "classifier", title: "Classifier", why: "Rates each notification. Local by default.",
                              status: ollama.ok ? .ok : .missing, detail: ollama.detail, required: true))
        list.append(SetupItem(id: "login", title: "Open at login", why: "Starts with your Mac and restarts if Atha crashes.",
                              status: LoginItem.service.status == .enabled ? .ok : .optional, detail: LoginItem.statusText, required: false))

        // Anything that was granted before and is not now.
        let known = Set(UserDefaults.standard.stringArray(forKey: Self.grantedKey) ?? [])
        let nowOK = Set(list.filter { $0.status == .ok }.map(\.id))
        revoked = list.filter { known.contains($0.id) && !nowOK.contains($0.id) && $0.id != "classifier" }.map(\.title)
        UserDefaults.standard.set(Array(nowOK.union(known.subtracting(list.map(\.id)))), forKey: Self.grantedKey)
        if !revoked.isEmpty { AthaLog.shared.debug("setup: previously granted now missing: \(revoked)") }
        items = list
    }

    func startLiveChecks() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let me = self
                Task { @MainActor in await me?.refresh() }
            }
        }
    }
    func stopLiveChecks() { timer?.invalidate(); timer = nil }

    func act(_ item: SetupItem) {
        guard let model else { return }
        switch item.id {
        case "accessibility":
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            model.openPrivacyPane("Privacy_Accessibility")
        case "notifications":
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                if !granted { DispatchQueue.main.async { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) } }
            }
        case "calendar": Task { _ = await model.sampler.calendar.requestAccess() }
        case "focus": Task { _ = await model.sampler.macFocus.requestAccess() }
        case "screen": CGRequestScreenCaptureAccess(); model.openPrivacyPane("Privacy_ScreenCapture")
        case "classifier": model.windowRequest = "settings"
        case "login": LoginItem.setEnabled(LoginItem.service.status != .enabled)
        default:
            if item.id.hasPrefix("browser:") {
                let id = String(item.id.dropFirst("browser:".count))
                let probe = model.sampler.browser
                Task.detached { _ = probe.permission(id, ask: true) }
            }
        }
        Task { try? await Task.sleep(nanoseconds: 800_000_000); await refresh() }
    }
}

struct OnboardingView: View {
    @ObservedObject var checker: SetupChecker
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set up Atha").font(.title2.bold())
            Text("Atha starts in Shadow mode: it decides and logs every notification but hides nothing until you switch to Active. Only Accessibility and a classifier are required; everything else makes decisions better.")
                .foregroundStyle(.secondary)
            if !checker.revoked.isEmpty {
                Label("Turned off since last time: \(checker.revoked.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            List(checker.items) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon(item.status)).foregroundStyle(color(item.status)).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.title).bold()
                            if item.required { Text("required").font(.caption2).padding(.horizontal, 4).background(.quaternary, in: Capsule()) }
                        }
                        Text(item.why).font(.caption).foregroundStyle(.secondary)
                        Text(item.detail).font(.caption)
                    }
                    Spacer()
                    if item.status != .ok || item.id == "login" {
                        Button(buttonTitle(item)) { checker.act(item) }.controlSize(.small)
                    }
                }
                .padding(.vertical, 2)
            }
            HStack {
                Button("Check again") { Task { await checker.refresh() } }
                Spacer()
                Button("Done") {
                    UserDefaults.standard.set(true, forKey: SetupChecker.doneKey)
                    dismissWindow(id: "onboarding")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(checker.items.contains { $0.required && $0.status == .missing })
            }
        }
        .padding()
        .frame(width: 560, height: 600)
        .task { await checker.refresh() }
        .onAppear { checker.startLiveChecks() }
        .onDisappear { checker.stopLiveChecks() }
    }

    private func buttonTitle(_ i: SetupItem) -> String {
        switch i.id {
        case "classifier": return "Open Settings"
        case "login": return i.status == .ok ? "Turn off" : "Turn on"
        default: return "Allow…"
        }
    }
    private func icon(_ s: SetupItem.Status) -> String {
        switch s { case .ok: return "checkmark.circle.fill"; case .missing: return "xmark.octagon.fill"; case .optional: return "circle.dashed"; case .unavailable: return "minus.circle" }
    }
    private func color(_ s: SetupItem.Status) -> Color {
        switch s { case .ok: return .green; case .missing: return .red; default: return .secondary }
    }
}
