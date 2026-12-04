import AppKit
import AthaCore
import SwiftUI

@main
struct AthaApp: App {
    /// Held, not observed: with @StateObject every published change re-evaluated the whole scene and made
    /// AppKit redraw the status item every 2 s (most of Atha's idle CPU). Views observe what they show.
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
        Window("Atha Digest", id: "digest") {
            DigestView(model: model)
        }
        .defaultSize(width: 680, height: 600)
        Window("Atha Review", id: "review") {
            ReviewView(model: model)
        }
        .defaultSize(width: 1080, height: 640)
        Window("Atha Signals", id: "signals") {
            SignalsView(model: model)
        }
        .defaultSize(width: 900, height: 640)
        Window("Atha Stats", id: "stats") {
            StatsView(model: model)
        }
        .defaultSize(width: 820, height: 640)
        Window("Welcome to Atha", id: "onboarding") {
            OnboardingView(checker: model.setup)
        }
        .windowResizability(.contentSize)
        Window("Atha Settings", id: "settings") {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)
    }
}

/// Always on screen, so it doubles as the place where code outside SwiftUI can ask for a window.
struct MenuBarLabel: View {
    let model: AppModel // not observed: the label redraws only when MenuBarState changes
    @ObservedObject var state: MenuBarState
    @Environment(\.openWindow) private var openWindow

    init(model: AppModel) { self.model = model; self.state = model.menuBar }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: state.icon)
            Text(state.text)
        }
        .onReceive(model.$windowRequest.compactMap { $0 }) { id in
            openWindow(id: id)
            NSApp.activate(ignoringOtherApps: true)
            model.windowRequest = nil
        }
    }
}

/// The menu bar popover: health, mode, current focus state with its "why", overrides, and actions.
struct MenuPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var showWhy: Bool
    private let showDeveloper: Bool

    init(model: AppModel, expandWhy: Bool = false, showDeveloper: Bool = DevMode.isOn) {
        self.model = model
        self.showDeveloper = showDeveloper
        _showWhy = State(initialValue: expandWhy)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.healthIssues) { issue in
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.title).bold()
                        Text(issue.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(issue.kind == .accessibility ? "Fix" : "Clear") { model.acknowledgeIssue(issue) }
                        .controlSize(.small)
                }
                .padding(8)
                .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }

            Picker("", selection: $model.settings.mode) {
                ForEach(OperatingMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(model.modeExplanation).font(.caption).foregroundStyle(.secondary)

            focusCard

            HStack(spacing: 6) {
                if let o = model.activeOverride {
                    Text("Override: \(o.kind == .focus ? "Focus" : "Free") until \(o.until.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                    Spacer()
                    Button("Clear") { model.clearOverride() }.controlSize(.small)
                } else {
                    Text("Focus for").font(.caption).foregroundStyle(.secondary)
                    ForEach([30, 60, 90], id: \.self) { m in
                        Button("\(m)m") { model.setOverride(.focus, minutes: m) }.controlSize(.small)
                    }
                    Spacer()
                    Button("I'm free 30m") { model.setOverride(.free, minutes: 30) }.controlSize(.small)
                }
            }

            if !model.latest.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Recent").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("Wrong call? Mark it ✗, or press \(HotKeys.wrongDisplay)").font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(model.latest) { d in
                        HStack(spacing: 6) {
                            DecisionBadge(d: d)
                            Text("\(d.notification.app) · \([d.notification.title, d.notification.body].first { !$0.isEmpty } ?? "")")
                                .font(.caption).lineLimit(1)
                            Spacer()
                            MarkButtons(model: model, d: d)
                        }
                    }
                }
            }
            Divider()
            row(model.pausedUntil.map { "Resume now (paused until \($0.formatted(date: .omitted, time: .shortened)))" } ?? "Pause for 1 hour",
                shortcut: HotKeys.pauseDisplay, icon: "pause.circle") { model.togglePauseOneHour() }
            row("Release all held (\(model.held.count))", shortcut: HotKeys.releaseDisplay, icon: "tray.and.arrow.up") {
                model.releaseAllHeld()
            }
            .disabled(model.held.isEmpty)
            Divider()
            row("Review decisions…", icon: "checklist") { show("review") }
            row("Digest (\(model.held.count) held)…", icon: "tray.full") { show("digest") }
            row("Signals…", icon: "waveform.path.ecg") { show("signals") }
            row("Weekly stats…", icon: "chart.bar") { show("stats") }
            row("Settings…", icon: "gearshape") { show("settings") }
            if showDeveloper { DeveloperMenu(model: model) }
            Divider()
            HStack {
                Text("Classifier: \(model.providerLine)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 360)
    }

    private var focusCard: some View {
        let f = model.focus
        let (threshold, _) = model.settings.thresholds.threshold(state: f.state, score: f.score)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: model.stateIcon)
                Text(f.state.label).font(.headline)
                Spacer()
                Text(String(format: "%.2f", f.score)).font(.title3.monospacedDigit().bold())
            }
            ProgressView(value: f.score).tint(model.stateColor)
            HStack {
                Text("Shows importance \(threshold)+").font(.caption)
                Spacer()
                Button(showWhy ? "Hide why" : "Why?") { showWhy.toggle() }.buttonStyle(.link).font(.caption)
            }
            if showWhy {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(f.signals) { s in
                        HStack {
                            Text(s.name).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(s.value).font(.caption)
                            if let e = s.effect, abs(e) >= 0.005 {
                                Text(String(format: "%+.2f", e)).font(.caption.monospacedDigit())
                                    .foregroundStyle(e >= 0 ? .green : .red)
                                    .frame(width: 40, alignment: .trailing)
                            }
                        }
                    }
                }
                .padding(6)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ title: String, shortcut: String? = nil, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).frame(width: 18)
                Text(title)
                Spacer()
                if let shortcut { Text(shortcut).font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func show(_ id: String) {
        openWindow(id: id)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Developer mode only: simulated banners and pretend toggles.
struct DeveloperMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu("Developer") {
            ForEach(Simulator.lowImportance) { s in Button(s.label) { Simulator.fire(s) } }
            Button(Simulator.normalDM.label) { Simulator.fire(Simulator.normalDM) }
            Button(Simulator.urgent.label) { Simulator.fire(Simulator.urgent) }
            if let vip = model.settings.vipSenders.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                Button(Simulator.vip(vip).label) { Simulator.fire(Simulator.vip(vip)) }
            }
            Divider()
            Toggle("Pretend a meeting is active", isOn: $model.pretendMeeting)
            Toggle("Pretend I'm presenting", isOn: $model.pretendPresenting)
            Divider()
            Button("Open log folder") { NSWorkspace.shared.open(AthaLog.shared.directory) }
        }
        .menuStyle(.borderlessButton)
    }
}
