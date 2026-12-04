import AppKit
import AthaCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            GeneralSettings(model: model).tabItem { Label("General", systemImage: "gearshape") }
            ClassifierSettings(model: model).tabItem { Label("Classifier", systemImage: "cpu") }
            RulesSettings(model: model).tabItem { Label("Rules", systemImage: "checkmark.shield") }
            ActivitySettingsView(model: model).tabItem { Label("Activity", systemImage: "waveform.path.ecg") }
            ThresholdSettings(model: model).tabItem { Label("Thresholds", systemImage: "slider.horizontal.3") }
        }
        .frame(width: 620, height: 640)
    }
}

// MARK: General

struct GeneralSettings: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("Mode") {
                Picker("Mode", selection: $model.settings.mode) {
                    ForEach(OperatingMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Text("Shadow decides and logs every banner but never hides one. Use it to calibrate in the Review window before switching to Active.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Presenting") {
                Toggle("Treat an external display as presenting", isOn: $model.settings.externalDisplayMeansPresenting)
                Text("Display mirroring, slide shows, and meeting screen-sharing always count as presenting.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Digest") {
                ListField(label: "Deliver at", values: $model.settings.digest.times, prompt: "12:00, 17:00")
                TextField("Morning brief at", text: Binding(get: { model.settings.digest.morningBrief ?? "" },
                                                            set: { model.settings.digest.morningBrief = $0.isEmpty ? nil : $0 }),
                          prompt: Text("08:30 (empty turns it off)"))
                Toggle("Deliver when a meeting ends", isOn: $model.settings.digest.afterMeetings)
                Button("Deliver a digest now") { model.deliverDigest(.manual) }.controlSize(.small)
                Text("24-hour times. A digest is one Atha notification that opens the digest window. Nothing is sent when nothing new is held.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("History") {
                Stepper("Keep history for \(model.settings.retentionDays) day\(model.settings.retentionDays == 1 ? "" : "s")",
                        value: $model.settings.retentionDays, in: 1...90)
            }
            Section("Startup") {
                Toggle("Open at login and restart if Atha crashes", isOn: Binding(
                    get: { LoginItem.isEnabled }, set: { LoginItem.setEnabled($0); model.objectWillChange.send() }))
                Text("Status: \(LoginItem.statusText)").font(.caption).foregroundStyle(.secondary)
                Button("Show setup checklist") { model.windowRequest = "onboarding" }.controlSize(.small)
            }
            Section("Hotkeys") {
                LabeledContent("Pause for 1 hour / resume", value: HotKeys.pauseDisplay)
                LabeledContent("Release all held", value: HotKeys.releaseDisplay)
                LabeledContent("That last one was wrong (hide it if still on screen)", value: HotKeys.wrongDisplay)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Classifier

struct ClassifierSettings: View {
    @ObservedObject var model: AppModel
    @State private var apiKey = ""
    @State private var keyStatus = ""
    @State private var testResult = ""
    @State private var testing = false

    var body: some View {
        Form {
            Section("Provider") {
                Picker("Provider", selection: $model.settings.provider) {
                    ForEach(ProviderKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                if model.settings.provider == .ollama {
                    TextField("Ollama URL", text: $model.settings.ollamaURL)
                    TextField("Model", text: $model.settings.ollamaModel)
                    Text("Install a model with `ollama pull \(model.settings.ollamaModel)`. For screenshots use a vision model such as gemma3:4b.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    TextField("Model", text: $model.settings.anthropicModel)
                    HStack {
                        SecureField("API key", text: $apiKey)
                        Button("Save to Keychain") {
                            keyStatus = Keychain.setAnthropicKey(apiKey) ? "Saved." : "Could not save."
                            apiKey = ""
                        }
                        .disabled(apiKey.isEmpty)
                        Button("Clear") { Keychain.setAnthropicKey(nil); keyStatus = "Cleared." }
                    }
                    Text(keyStatus.isEmpty ? keySource : "\(keyStatus) \(keySource)").font(.caption).foregroundStyle(.secondary)
                    Text("Notification text and context (frontmost app, activity state, tab category) are sent to Anthropic.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Stepper(String(format: "Timeout: %.1f s (then SHOW)", model.settings.classifierTimeout),
                        value: $model.settings.classifierTimeout, in: 0.5...AppSettings.maxClassifierTimeout, step: 0.25)
                HStack {
                    Button(testing ? "Testing…" : "Check connection") {
                        testing = true
                        Task { testResult = await model.testClassifier(); testing = false }
                    }
                    .disabled(testing)
                    Text(testResult).font(.caption).textSelection(.enabled).lineLimit(3)
                }
            }
            Section("Screenshots") {
                Toggle("Attach a screenshot of the frontmost window", isOn: $model.settings.screenshotsEnabled)
                Toggle("Allow screenshots to be sent to a remote provider", isOn: $model.settings.allowScreenshotsToRemote)
                    .disabled(model.settings.provider != .anthropic)
                HStack {
                    Text("Screen Recording: \(model.screenRecordingGranted ? "granted" : "not granted")")
                        .font(.caption).foregroundStyle(.secondary)
                    if !model.screenRecordingGranted {
                        Button("Open Settings") { model.openPrivacyPane("Privacy_ScreenCapture") }.controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var keySource: String {
        if Keychain.hasStoredKey { return "Using the key stored in Keychain." }
        if ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false { return "Using ANTHROPIC_API_KEY from the environment." }
        return "No key configured."
    }
}

// MARK: Rules

struct RulesSettings: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("Never hold") {
                Toggle("Security and verification codes, sign-in alerts", isOn: $model.settings.protection.securityCodes)
                Toggle("Phone and FaceTime calls", isOn: $model.settings.protection.calls)
                ListField(label: "Call apps", values: $model.settings.protection.callApps).disabled(!model.settings.protection.calls)
                Toggle("Calendar events starting soon", isOn: $model.settings.protection.calendarSoon)
                ListField(label: "Calendar apps", values: $model.settings.protection.calendarApps).disabled(!model.settings.protection.calendarSoon)
            }
            Section("Per app") {
                let names = Array(Set(model.seenApps.map(\.app)).union(model.settings.appRules.keys)).sorted { a, b in
                    (model.seenApps.first { $0.app == a }?.count ?? 0) > (model.seenApps.first { $0.app == b }?.count ?? 0)
                }
                if names.isEmpty { Text("Apps appear here once Atha has seen their notifications.").foregroundStyle(.secondary) }
                ForEach(names, id: \.self) { app in
                    Picker(selection: Binding(
                        get: { model.settings.appRules[app] ?? .decide },
                        set: { model.settings.appRules[app] = $0 == .decide ? nil : $0 })) {
                        ForEach(AppRule.allCases, id: \.self) { Text($0.label).tag($0) }
                    } label: {
                        Text(app) + Text(model.seenApps.first { $0.app == app }.map { "  \($0.count)" } ?? "").foregroundColor(.secondary)
                    }
                }
            }
            Section("Always show") {
                ListField(label: "VIP senders", values: $model.settings.vipSenders, prompt: "Dana Lee, Priya")
                ListField(label: "Keywords", values: $model.settings.keywords, prompt: "urgent, on-call")
                Text("Whole-word, case-insensitive match on title, subtitle and body. These, and the categories above, are shown even while presenting. Apps are matched by the name on the banner.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Activity

struct ActivitySettingsView: View {
    @ObservedObject var model: AppModel
    @State private var browserStatus: [String: String] = [:]
    @State private var newBundle = ""
    @State private var newCategory: ActivityCategory = .focus

    var body: some View {
        Form {
            Section("Browser tabs") {
                Toggle("Read the active tab's domain", isOn: $model.settings.activity.browserTabs)
                Text("Only the domain and a category are used. Full addresses, titles and page content are never stored, and private or incognito windows are ignored.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(BrowserProbe.supported.values.sorted { $0.name < $1.name }, id: \.bundleID) { b in
                    HStack {
                        Text(b.name)
                        Spacer()
                        Text(browserStatus[b.bundleID] ?? "…").font(.caption).foregroundStyle(.secondary)
                        Button("Allow…") {
                            let id = b.bundleID
                            Task.detached {
                                let p = await model.sampler.browser.permission(id, ask: true)
                                await MainActor.run { browserStatus[id] = describe(p, installed: true) }
                            }
                        }
                        .controlSize(.small)
                        .disabled(!isInstalled(b.bundleID))
                    }
                }
                Toggle("Label unknown domains with the classifier", isOn: $model.settings.activity.labelUnknownDomains)
                Text("Sends the domain and page title to your chosen provider once per domain; the label is cached for 30 days. The title is not kept.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Calendar and Focus") {
                Toggle("Use calendar events (meetings and focus blocks)", isOn: $model.settings.activity.calendar)
                HStack {
                    Text("Calendar access: \(model.sampler.calendar.status)").font(.caption)
                    Spacer()
                    Button("Allow…") { Task { _ = await model.sampler.calendar.requestAccess(); model.objectWillChange.send() } }
                        .controlSize(.small)
                }
                HStack {
                    Text("macOS Focus status: \(model.sampler.macFocus.status)").font(.caption)
                    Spacer()
                    Button("Allow…") { Task { _ = await model.sampler.macFocus.requestAccess(); model.objectWillChange.send() } }
                        .controlSize(.small)
                }
            }
            Section("Domains") {
                ListField(label: "Focus domains", values: $model.settings.activity.focusDomains)
                ListField(label: "Leisure domains", values: $model.settings.activity.leisureDomains)
                Text("A domain also covers its subdomains. *.edu matches any .edu site.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Apps") {
                ForEach(model.settings.activity.appCategories.keys.sorted(), id: \.self) { id in
                    HStack {
                        Text(appName(id)).lineLimit(1)
                        Text(id).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { model.settings.activity.appCategories[id] ?? .neutral },
                            set: { model.settings.activity.appCategories[id] = $0 })) {
                            ForEach(ActivityCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden().frame(width: 140)
                        Button { model.settings.activity.appCategories[id] = nil } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("Bundle id (e.g. com.figma.Desktop)", text: $newBundle)
                    Picker("", selection: $newCategory) {
                        ForEach(ActivityCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().frame(width: 140)
                    Button("Add") {
                        let id = newBundle.trimmingCharacters(in: .whitespaces)
                        guard !id.isEmpty else { return }
                        model.settings.activity.appCategories[id] = newCategory
                        newBundle = ""
                    }
                }
                Button("Reset apps to defaults") { model.settings.activity.appCategories = ActivitySettings.defaultAppCategories }
                    .controlSize(.small)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshBrowserStatus)
    }

    private func refreshBrowserStatus() {
        let probe = model.sampler.browser
        probe.invalidatePermissionCache()
        for id in BrowserProbe.supported.keys {
            let installed = isInstalled(id)
            Task.detached {
                let p = probe.permission(id, ask: false)
                await MainActor.run { browserStatus[id] = describe(p, installed: installed) }
            }
        }
    }

    private func isInstalled(_ bundleID: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }

    private func describe(_ p: BrowserProbe.Permission, installed: Bool) -> String {
        guard installed else { return "not installed" }
        switch p {
        case .granted: return "allowed"
        case .denied: return "denied (enable in System Settings > Privacy > Automation)"
        case .notDetermined: return "not asked yet"
        case .notRunning: return "open it to check"
        case .unknown: return "unknown"
        }
    }

    private func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID.components(separatedBy: ".").last ?? bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

// MARK: Thresholds

struct ThresholdSettings: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("Importance needed to show") {
                ForEach(Thresholds.Band.allCases, id: \.self) { band in
                    Stepper("\(band.label): \(model.settings.thresholds.value(for: band))+",
                            value: Binding(get: { model.settings.thresholds.value(for: band) },
                                           set: { model.settings.thresholds.set(band, $0) }), in: 0...10)
                }
                Text("Notifications rated below the threshold are held. A notification related to what you're doing gets +1.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Score cutoffs") {
                Slider(value: $model.settings.thresholds.lowScoreBelow, in: 0.05...0.5, step: 0.05) {
                    Text(String(format: "Low below %.2f", model.settings.thresholds.lowScoreBelow))
                }
                Slider(value: $model.settings.thresholds.highScoreAbove, in: 0.5...0.95, step: 0.05) {
                    Text(String(format: "High above %.2f", model.settings.thresholds.highScoreAbove))
                }
            }
            Section {
                Button("Reset thresholds to defaults") { model.settings.thresholds = Thresholds() }
            }
        }
        .formStyle(.grouped)
    }
}

/// Comma-separated list editor.
struct ListField: View {
    let label: String
    @Binding var values: [String]
    var prompt: String = ""
    var body: some View {
        TextField(label, text: Binding(
            get: { values.joined(separator: ", ") },
            set: { values = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }),
                  prompt: Text(prompt))
    }
}
