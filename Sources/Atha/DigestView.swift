import AthaCore
import SwiftUI

struct DigestView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            HeldView(model: model).tabItem { Text("Held (\(model.held.count))") }
            RecentView(model: model).tabItem { Text("All Decisions") }
            ContextView(model: model).tabItem { Text("Context") }
        }
        .padding(.top, 8)
        .frame(minWidth: 560, minHeight: 420)
        .onAppear { model.digestVisible = true; model.refresh() }
        .onDisappear { model.digestVisible = false }
    }
}

struct HeldView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.held.isEmpty {
            ContentUnavailableView("Nothing held", systemImage: "tray",
                                   description: Text("Notifications Atha hides will collect here."))
        } else {
            List {
                ForEach(model.heldGroups, id: \.app) { group in
                    Section {
                        ForEach(group.items) { d in
                            DecisionRow(model: model, d: d, showRelease: true)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(group.app).font(.headline)
                                Text("\(group.items.count)").foregroundStyle(.secondary)
                                Spacer()
                                Button("Release All") { model.releaseAll(app: group.app) }
                                    .buttonStyle(.link).font(.caption)
                            }
                            Text(model.summaries[group.app] ?? "Summarizing…")
                                .font(.subheadline).foregroundStyle(.secondary).italic()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }
}

struct RecentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.recent.isEmpty {
            ContentUnavailableView("No decisions yet", systemImage: "list.bullet",
                                   description: Text("Try Simulate Notification in the menu bar."))
        } else {
            List(model.recent) { d in DecisionRow(model: model, d: d, showRelease: d.status == .held) }
        }
    }
}

struct DecisionRow: View {
    @ObservedObject var model: AppModel
    let d: StoredDecision
    let showRelease: Bool

    var body: some View {
        let n = d.notification
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                ActionBadge(d: d)
                Text(n.app).font(.caption).foregroundStyle(.secondary)
                if !n.title.isEmpty { Text(n.title).bold().lineLimit(1) }
                Spacer()
                Text(n.receivedAt, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            if !n.subtitle.isEmpty { Text(n.subtitle).font(.callout) }
            Text(n.body).lineLimit(3).font(.callout)
            HStack(alignment: .firstTextBaseline) {
                Text(why).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                if showRelease { Button("Release") { model.release(d) }.controlSize(.small) }
                Button { model.setFeedback(d, rating: 1) } label: {
                    Image(systemName: d.feedback == 1 ? "hand.thumbsup.fill" : "hand.thumbsup")
                }
                .buttonStyle(.borderless).help("Good decision")
                Button { model.setFeedback(d, rating: -1) } label: {
                    Image(systemName: d.feedback == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                }
                .buttonStyle(.borderless).help("Wrong decision")
            }
        }
        .padding(.vertical, 3)
    }

    private var why: String {
        var s = "Why: \(d.decision.reason)"
        if let i = d.decision.importance { s += " · importance \(i)" }
        s += " · \(d.decision.source.rawValue)"
        if d.decision.latencyMs > 0 { s += " · \(d.decision.latencyMs) ms" }
        return s
    }
}

struct ActionBadge: View {
    let d: StoredDecision
    var body: some View {
        let (label, color): (String, Color) = switch (d.decision.action, d.status) {
        case (.hold, .released): ("RELEASED", .blue)
        case (.hold, _): ("HELD", .orange)
        case (.show, _): ("SHOWN", .green)
        }
        Text(label).font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.2), in: Capsule()).foregroundStyle(color)
    }
}

struct ContextView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            if let c = model.context {
                LabeledContent("Mode", value: c.mode.rawValue.capitalized + (c.overridden ? " (Debug override)" : ""))
                LabeledContent("Frontmost app", value: c.frontmostApp ?? "–")
                LabeledContent("Window title", value: c.windowTitle ?? "–")
                LabeledContent("Meeting", value: c.meetingApp ?? "none detected")
                LabeledContent("Screen sharing", value: c.screenSharingReason ?? "none detected")
                LabeledContent("Presenting", value: c.presentingReason ?? "no")
                LabeledContent("Displays", value: "\(c.externalDisplays) external\(c.mirrored ? ", mirrored" : "")")
            } else {
                Text("Gathering context…")
            }
            Section("Permissions") {
                LabeledContent("Accessibility", value: model.axTrusted ? "Granted" : "Not granted")
                LabeledContent("Screen Recording", value: model.screenRecordingGranted ? "Granted" : "Not granted (only needed for screenshots)")
            }
            Button("Refresh") { model.refreshContext() }
        }
        .formStyle(.grouped)
    }
}
