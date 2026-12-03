import AthaCore
import SwiftUI

struct DigestView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            HeldView(model: model).tabItem { Text("Digest (\(model.held.count))") }
            ContextView(model: model).tabItem { Text("Context") }
        }
        .padding(.top, 8)
        .frame(minWidth: 600, minHeight: 460)
        .onAppear { model.digestVisible = true; model.refresh() }
        .onDisappear { model.digestVisible = false }
    }
}

struct HeldView: View {
    @ObservedObject var model: AppModel
    @State private var notOpened: UUID?

    var body: some View {
        if model.held.isEmpty {
            ContentUnavailableView("Nothing held", systemImage: "tray",
                                   description: Text(model.settings.effectiveMode() == .shadow
                                                     ? "Shadow mode never holds anything. Use Review to see what it would have held."
                                                     : "Notifications Atha holds collect here."))
        } else {
            List {
                if let s = model.digestSummary { Section { SummaryCard(model: model, summary: s) } }
                ForEach(model.digestGroups) { group in
                    Section {
                        ForEach(group.items) { d in
                            DigestRow(model: model, d: d, failedToOpen: notOpened == d.notification.id) {
                                if !model.openOriginal(d) { notOpened = d.notification.id }
                            }
                        }
                    } header: {
                        HStack {
                            Text(group.app).font(.headline)
                            Text("· \(group.thread)").foregroundStyle(.secondary).lineLimit(1)
                            Text("\(group.items.count)").font(.caption).padding(.horizontal, 5)
                                .background(.quaternary, in: Capsule())
                            Spacer()
                            Button("Release") { model.releaseGroup(group) }.buttonStyle(.link).font(.caption)
                        }
                    }
                }
            }
        }
    }
}

struct SummaryCard: View {
    @ObservedObject var model: AppModel
    let summary: DigestSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(summary.headline).font(.callout)
                Spacer()
                if !summary.fromModel { Text("by importance").font(.caption2).foregroundStyle(.secondary) }
            }
            bucket("Needs a decision", summary.needsDecision, color: .red)
            bucket("Informational", summary.informational, color: .blue)
            bucket("Can ignore", summary.ignore, color: .secondary)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func bucket(_ title: String, _ ids: [UUID], color: Color) -> some View {
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title) (\(ids.count))").font(.caption.bold()).foregroundStyle(color)
                ForEach(ids.prefix(5), id: \.self) { id in
                    if let d = model.held.first(where: { $0.notification.id == id }) {
                        Text("• \(d.notification.app): \(headline(d.notification))").font(.caption).lineLimit(1)
                    }
                }
                if ids.count > 5 { Text("and \(ids.count - 5) more").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func headline(_ n: NotificationItem) -> String {
        [n.title, n.body].filter { !$0.isEmpty }.joined(separator: " — ")
    }
}

struct DigestRow: View {
    @ObservedObject var model: AppModel
    let d: StoredDecision
    let failedToOpen: Bool
    let open: () -> Void

    var body: some View {
        let n = d.notification
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if let i = d.decision.importance {
                    Text("\(i)").font(.caption.monospacedDigit().bold()).frame(width: 18)
                        .padding(.vertical, 1).background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                }
                if !n.subtitle.isEmpty { Text(n.subtitle).bold().lineLimit(1) }
                Spacer()
                Text(n.receivedAt, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            Text(n.body).lineLimit(3).font(.callout)
            HStack(alignment: .firstTextBaseline) {
                Text(d.decision.reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                if failedToOpen { Text("App not found on this Mac").font(.caption).foregroundStyle(.orange) }
                Button(n.fromIPhone ? "Open on iPhone" : "Open \(n.app)", action: open).controlSize(.small)
                    .help(n.fromIPhone ? "Forwarded from your iPhone; opens iPhone Mirroring" : "Open \(n.app)")
                Button("Release") { model.release(d) }.controlSize(.small)
                MarkButtons(model: model, d: d)
            }
        }
        .padding(.vertical, 3)
    }
}

struct ContextView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            if let c = model.context {
                LabeledContent("State", value: "\(model.focus.state.label) · \(String(format: "%.2f", model.focus.score))")
                LabeledContent("Frontmost app", value: c.frontmostApp ?? "–")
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
        }
        .formStyle(.grouped)
    }
}
