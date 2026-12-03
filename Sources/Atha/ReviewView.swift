import AthaCore
import SwiftUI

/// Every decision with its notification, context and reason, marked right or wrong by the user.
/// This is the calibration tool for shadow mode.
struct ReviewView: View {
    @ObservedObject var model: AppModel
    @State private var selection: StoredDecision.ID?

    init(model: AppModel, initialSelection: StoredDecision.ID? = nil) {
        self.model = model
        _selection = State(initialValue: initialSelection)
    }
    @State private var search = ""

    private var rows: [StoredDecision] {
        guard !search.isEmpty else { return model.reviewRows }
        return model.reviewRows.filter {
            "\($0.notification.app) \($0.notification.title) \($0.notification.subtitle) \($0.notification.body) \($0.decision.reason)"
                .localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Show", selection: $model.reviewFilter) {
                    ForEach(DecisionFilter.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 460)
                Spacer()
                Text(summary).font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
            ForEach(model.suggestions) { s in
                HStack {
                    Image(systemName: "lightbulb").foregroundStyle(.yellow)
                    Text(s.message)
                    Text("(\(s.marks) reviewed)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Apply") { model.apply(s) }
                    Button("Not now") { model.dismiss(s) }
                }
                .padding(8)
                .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 8)
            }
            HSplitView {
                table.frame(minWidth: 620)
                detail.frame(minWidth: 260, idealWidth: 300)
            }
        }
        .searchable(text: $search, placement: .toolbar)
        .frame(minWidth: 940, minHeight: 480)
        .onAppear { model.reviewVisible = true }
        .onDisappear { model.reviewVisible = false }
    }

    private var summary: String {
        let all = model.reviewRows
        let marked = all.filter { $0.feedback != nil }.count
        let wrong = all.filter { $0.feedback == -1 }.count
        return "\(all.count) decisions · \(marked) reviewed · \(wrong) wrong"
    }

    private var table: some View {
        Table(rows, selection: $selection) {
            TableColumn("Time") { d in
                Text(d.notification.receivedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 95)
            TableColumn("Notification") { d in
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.notification.app).font(.caption).foregroundStyle(.secondary)
                    Text(headline(d.notification)).lineLimit(1)
                    if !d.notification.body.isEmpty { Text(d.notification.body).font(.caption).lineLimit(1) }
                }
            }
            .width(min: 180, ideal: 240)
            TableColumn("Context") { d in Text(contextLine(d)).font(.caption).lineLimit(2) }
                .width(min: 90, ideal: 120)
            TableColumn("State") { d in Text(stateLine(d)).font(.caption.monospaced()).lineLimit(2) }
                .width(min: 110, ideal: 150)
            TableColumn("Decision") { d in DecisionBadge(d: d) }
                .width(min: 80, ideal: 90)
            TableColumn("Reason") { d in Text(d.decision.reason).font(.caption).lineLimit(2).help(d.decision.reason) }
                .width(min: 140, ideal: 220)
            TableColumn("Right?") { d in MarkButtons(model: model, d: d) }
                .width(min: 70, ideal: 76)
        }
    }

    @ViewBuilder private var detail: some View {
        if let id = selection, let d = rows.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { DecisionBadge(d: d); Spacer(); MarkButtons(model: model, d: d) }
                    Group {
                        LabeledContent("App", value: d.notification.app)
                        if d.notification.sourceApp != d.notification.app {
                            LabeledContent("Source", value: d.notification.sourceApp)
                        }
                        if !d.notification.title.isEmpty { LabeledContent("Title", value: d.notification.title) }
                        if !d.notification.subtitle.isEmpty { LabeledContent("Subtitle", value: d.notification.subtitle) }
                    }
                    Text(d.notification.body).textSelection(.enabled)
                    Divider()
                    Text("Why").font(.headline)
                    Text(d.decision.reason).textSelection(.enabled)
                    LabeledContent("Stage", value: d.decision.source.rawValue)
                    if let i = d.decision.importance { LabeledContent("Importance", value: "\(i)\(d.decision.related ? " (+1 related)" : "")") }
                    if let s = d.decision.focusState { LabeledContent("State", value: s.label) }
                    if let sc = d.decision.focusScore { LabeledContent("Focus score", value: String(format: "%.2f", sc)) }
                    if let th = d.decision.threshold { LabeledContent("Threshold", value: "\(th)\(d.decision.thresholdBand.map { " (\($0.rawValue))" } ?? "")") }
                    LabeledContent("Mode", value: d.mode.label)
                    if let p = d.decision.provider { LabeledContent("Model", value: "\(p) · \(d.decision.model ?? "")") }
                    LabeledContent("Pipeline", value: "\(d.decision.latencyMs) ms")
                    if let t = d.totalMs { LabeledContent("Detect → done", value: "\(t) ms") }
                    if let dis = d.dismissed { LabeledContent("Dismissed", value: dis ? "yes" : "failed") }
                    if d.feedback != nil, let mc = model.markContext(d), let st = mc.state {
                        LabeledContent("Marked in", value: "\(st.label)\(mc.score.map { String(format: " %.2f", $0) } ?? "")")
                    }
                    let shots = model.examples(for: d)
                    if !shots.isEmpty {
                        Divider()
                        Text("Examples used (\(shots.count))").font(.headline)
                        ForEach(shots) { e in
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(e.notification.app): \([e.notification.title, e.notification.body].filter { !$0.isEmpty }.joined(separator: " — "))")
                                    .font(.caption).lineLimit(2)
                                Text("Atha \(e.decision.action == .show ? "showed" : "held") it · you said \(e.feedback == 1 ? "right" : "wrong")")
                                    .font(.caption2).foregroundStyle(e.feedback == 1 ? .green : .red)
                            }
                        }
                    }
                    Divider()
                    Text("Context").font(.headline)
                    if let c = d.context {
                        LabeledContent("Mode", value: c.mode.rawValue)
                        LabeledContent("Frontmost", value: "\(c.frontmostApp ?? "–")\(c.appCategory.map { " · \($0.rawValue)" } ?? "")")
                        if let t = c.tabCategory { LabeledContent("Tab", value: "\(c.tabDomain ?? "?") · \(t.rawValue)") }
                        if let m = c.meetingApp { LabeledContent("Meeting", value: m) }
                        if let p = c.presentingReason { LabeledContent("Presenting", value: p) }
                        if let s = c.screenSharingReason { LabeledContent("Sharing", value: s) }
                    } else {
                        Text("No context recorded").foregroundStyle(.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView("Select a decision", systemImage: "checklist",
                                   description: Text("Mark each one right or wrong to calibrate Atha."))
        }
    }

    private func headline(_ n: NotificationItem) -> String {
        [n.title, n.subtitle].filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty(n.body)
    }

    private func contextLine(_ d: StoredDecision) -> String {
        guard let c = d.context else { return "–" }
        return [c.mode.rawValue, c.frontmostApp].compactMap { $0 }.joined(separator: " · ")
    }

    private func stateLine(_ d: StoredDecision) -> String {
        guard let s = d.decision.focusState else { return "–" }
        let score = d.decision.focusScore.map { String(format: " %.2f", $0) } ?? ""
        let th = d.decision.threshold.map { " ≥\($0)" } ?? ""
        return "\(s.label)\(score)\(th)"
    }
}

struct DecisionBadge: View {
    let d: StoredDecision
    var body: some View {
        let (label, color): (String, Color) = switch (d.decision.action, d.status) {
        case (.hold, .wouldHold): ("WOULD HOLD", .purple)
        case (.hold, .released): ("RELEASED", .blue)
        case (.hold, _): ("HELD", .orange)
        case (.show, _): ("SHOWN", .green)
        }
        Text(label).font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule()).foregroundStyle(color)
    }
}

struct MarkButtons: View {
    @ObservedObject var model: AppModel
    let d: StoredDecision
    var body: some View {
        HStack(spacing: 6) {
            Button { model.mark(d, right: true) } label: {
                Image(systemName: d.feedback == 1 ? "checkmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(d.feedback == 1 ? .green : .secondary)
            }
            .help("Right decision")
            Button { model.mark(d, right: false) } label: {
                Image(systemName: d.feedback == -1 ? "xmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(d.feedback == -1 ? .red : .secondary)
            }
            .help("Wrong decision")
        }
        .buttonStyle(.borderless)
    }
}

extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
