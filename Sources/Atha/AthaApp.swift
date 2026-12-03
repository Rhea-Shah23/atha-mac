import AppKit
import AthaCore
import SwiftUI

@main
struct AthaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.menuIcon)
            if model.settings.effectiveMode() == .active, !model.held.isEmpty { Text("\(model.held.count)") }
        }
        Window("Atha Digest", id: "digest") {
            DigestView(model: model)
        }
        .defaultSize(width: 680, height: 600)
        Window("Atha Review", id: "review") {
            ReviewView(model: model)
        }
        .defaultSize(width: 1080, height: 640)
        Window("Atha Settings", id: "settings") {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let issues = model.healthIssues
        if !issues.isEmpty {
            ForEach(issues) { issue in
                Button("⚠️ \(issue.title)") { model.acknowledgeIssue(issue) }
                Text(issue.detail)
            }
            Text(issues.contains { $0.kind == .accessibility } ? "Click the warning to open Settings." : "Click a warning to clear it.")
            Divider()
        }
        Text(model.statusLine)
        Text("Classifier: \(model.providerLine)")
        Divider()
        Picker("Mode", selection: $model.settings.mode) {
            Text("Shadow: decide and log, never hide").tag(OperatingMode.shadow)
            Text("Active: hide held banners").tag(OperatingMode.active)
            Text("Paused: show everything").tag(OperatingMode.paused)
        }
        .pickerStyle(.inline)
        Divider()
        if let until = model.pausedUntil {
            Button("Resume Now (paused until \(until.formatted(date: .omitted, time: .shortened)))  \(HotKeys.pauseDisplay)") {
                model.togglePauseOneHour()
            }
        } else {
            Button("Pause for 1 Hour  \(HotKeys.pauseDisplay)") { model.togglePauseOneHour() }
        }
        Button("Release All Held (\(model.held.count))  \(HotKeys.releaseDisplay)") { model.releaseAllHeld() }
            .disabled(model.held.isEmpty)
        Divider()
        Button("Review Decisions…") { show("review") }
            .keyboardShortcut("r")
        Button("Open Digest (\(model.held.count) held)") { show("digest") }
            .keyboardShortcut("d")
        if DevMode.isOn { developerMenus }
        Divider()
        Button("Settings…") { show("settings") }
            .keyboardShortcut(",")
        Button("Quit Atha") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    @ViewBuilder private var developerMenus: some View {
        Menu("Simulate Notification") {
            ForEach(Simulator.lowImportance) { s in Button(s.label) { Simulator.fire(s) } }
            Button(Simulator.normalDM.label) { Simulator.fire(Simulator.normalDM) }
            Button(Simulator.urgent.label) { Simulator.fire(Simulator.urgent) }
            if let vip = firstVIP {
                Button(Simulator.vip(vip).label) { Simulator.fire(Simulator.vip(vip)) }
            } else {
                Button("VIP sender (add a VIP in Settings first)") {}.disabled(true)
            }
            Divider()
            Button("Demo sequence: low, urgent\(firstVIP == nil ? "" : ", VIP"), low") {
                var seq = [Simulator.lowImportance[0], Simulator.urgent]
                if let vip = firstVIP { seq.append(Simulator.vip(vip)) }
                seq.append(Simulator.lowImportance[1])
                Simulator.fireSequence(seq)
            }
        }
        Menu("Debug") {
            Toggle("Pretend a Meeting Is Active", isOn: $model.pretendMeeting)
            Toggle("Pretend I'm Presenting", isOn: $model.pretendPresenting)
            Divider()
            Button("Open Log Folder") { NSWorkspace.shared.open(AthaLog.shared.directory) }
        }
    }

    private var firstVIP: String? {
        model.settings.vipSenders.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    private func show(_ id: String) {
        openWindow(id: id)
        NSApp.activate(ignoringOtherApps: true)
    }
}
