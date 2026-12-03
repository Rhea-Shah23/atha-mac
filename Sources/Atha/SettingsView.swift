import AthaCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var apiKey = ""
    @State private var keyStatus = ""
    @State private var vipText = ""
    @State private var keywordText = ""
    @State private var testResult = ""
    @State private var testing = false

    var body: some View {
        Form {
            Section("General") {
                Picker("Mode", selection: $model.settings.mode) {
                    ForEach(OperatingMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Text("Shadow decides and logs every banner but never hides one. Use it to calibrate in the Review window before switching to Active.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Hold everything during meetings", isOn: $model.settings.holdDuringMeetings)
                Toggle("Treat an external display as presenting", isOn: $model.settings.externalDisplayMeansPresenting)
                Text("Display mirroring, slide shows, and meeting screen-sharing always count as presenting.")
                    .font(.caption).foregroundStyle(.secondary)
                Stepper("Keep history for \(model.settings.retentionDays) day\(model.settings.retentionDays == 1 ? "" : "s")",
                        value: $model.settings.retentionDays, in: 1...90)
                Stepper(String(format: "Classifier timeout: %.1f s (then SHOW)", model.settings.classifierTimeout),
                        value: $model.settings.classifierTimeout, in: 0.5...10, step: 0.5)
            }

            Section("Classifier") {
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
                    Text("Notification text and context (frontmost app, window title) are sent to Anthropic.")
                        .font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    Button(testing ? "Testing…" : "Test Classifier") {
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

            Section("Never hold") {
                Toggle("Security and verification codes, sign-in alerts", isOn: $model.settings.protection.securityCodes)
                Toggle("Phone and FaceTime calls", isOn: $model.settings.protection.calls)
                appList("Call apps", $model.settings.protection.callApps).disabled(!model.settings.protection.calls)
                Toggle("Calendar events starting soon", isOn: $model.settings.protection.calendarSoon)
                appList("Calendar apps", $model.settings.protection.calendarApps).disabled(!model.settings.protection.calendarSoon)
                Text("These, VIPs and keywords are always shown, even while presenting. Apps are matched by the name shown on the banner.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Always show (one per line)") {
                VStack(alignment: .leading) {
                    Text("VIP senders").font(.caption)
                    TextEditor(text: $vipText).frame(height: 60).font(.body.monospaced())
                        .onChange(of: vipText) { _, v in model.settings.vipSenders = lines(v) }
                }
                VStack(alignment: .leading) {
                    Text("Keywords").font(.caption)
                    TextEditor(text: $keywordText).frame(height: 60).font(.body.monospaced())
                        .onChange(of: keywordText) { _, v in model.settings.keywords = lines(v) }
                }
                Text("Case-insensitive whole-word match on title, subtitle and body. These override everything, including presenting.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Permissions") {
                HStack {
                    Text("Accessibility: \(model.axTrusted ? "granted" : "not granted")")
                    if !model.axTrusted {
                        Button("Open Settings") { model.openPrivacyPane("Privacy_Accessibility") }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .frame(minHeight: 640)
        .onAppear {
            vipText = model.settings.vipSenders.joined(separator: "\n")
            keywordText = model.settings.keywords.joined(separator: "\n")
        }
    }

    private var keySource: String {
        if Keychain.hasStoredKey { return "Using the key stored in Keychain." }
        if ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false { return "Using ANTHROPIC_API_KEY from the environment." }
        return "No key configured."
    }

    private func appList(_ label: String, _ binding: Binding<[String]>) -> some View {
        TextField(label, text: Binding(
            get: { binding.wrappedValue.joined(separator: ", ") },
            set: { binding.wrappedValue = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
    }

    private func lines(_ s: String) -> [String] {
        s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
