import AppKit
import AthaCore
import Charts
import SwiftUI
import UniformTypeIdentifiers

/// Weekly numbers: is Atha working? Counts and timings only.
struct StatsView: View {
    @ObservedObject var model: AppModel
    @State private var weeksAgo = 0
    @State private var days: [DailyStats] = []
    @State private var exportMessage = ""

    var body: some View {
        let t = StatsBuilder.total(days)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Picker("", selection: $weeksAgo) {
                        Text("Last 7 days").tag(0); Text("The 7 days before").tag(1); Text("Two weeks back").tag(2)
                    }
                    .pickerStyle(.segmented).frame(width: 380).labelsHidden()
                    Spacer()
                    Button("Export JSON…", action: export)
                }
                if !exportMessage.isEmpty { Text(exportMessage).font(.caption).foregroundStyle(.secondary) }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    Tile("Banners seen", "\(t.seen)")
                    Tile("Held / shown", "\(t.held) / \(t.shown)", t.wouldHold > 0 ? "+\(t.wouldHold) would hold (shadow)" : nil)
                    Tile("Marked wrong", "\(t.markedWrong)", "\(t.wrongHolds) holds, \(t.wrongShows) shows of \(t.markedRight + t.markedWrong) reviewed")
                    Tile("Holds you agreed with", t.holdAgreement.map { String(format: "%.0f%%", $0 * 100) } ?? "–",
                         "\(t.holdsMarkedRight + t.holdsMarkedWrong) holds reviewed")
                    Tile("Interruptions avoided", "\(t.interruptionsAvoided)",
                         t.wouldHaveAvoided > 0 ? "estimated; \(t.wouldHaveAvoided) more in shadow mode" : "estimated: hidden and not released")
                    Tile("Time to dismissal", t.medianDismissalMs.map { "\($0) ms" } ?? "–",
                         t.p90DismissalMs.map { "p90 \($0) ms" } ?? "no dismissals yet")
                }

                GroupBox("Per day") {
                    Chart {
                        ForEach(days) { d in
                            BarMark(x: .value("Day", short(d.day)), y: .value("Count", d.summary.shown)).foregroundStyle(by: .value("Kind", "shown"))
                            BarMark(x: .value("Day", short(d.day)), y: .value("Count", d.summary.held)).foregroundStyle(by: .value("Kind", "held"))
                            BarMark(x: .value("Day", short(d.day)), y: .value("Count", d.summary.wouldHold)).foregroundStyle(by: .value("Kind", "would hold"))
                        }
                    }
                    .frame(height: 180)
                }

                HStack(alignment: .top, spacing: 12) {
                    GroupBox("Decisions by state") {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(t.byState.sorted { $0.value > $1.value }, id: \.key) { k, v in
                                HStack { Text(k).font(.caption.monospaced()); Spacer(); Text("\(v)").monospacedDigit() }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    GroupBox("Most held apps") {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(t.heldByApp.sorted { $0.value > $1.value }.prefix(6), id: \.key) { k, v in
                                HStack { Text(k); Spacer(); Text("\(v)").monospacedDigit() }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    GroupBox("Health") {
                        VStack(alignment: .leading, spacing: 3) {
                            LabeledContent("Classifier fallbacks", value: "\(t.fallbacks)")
                            LabeledContent("Failed dismissals", value: "\(t.dismissFailures)")
                            LabeledContent("Released by you", value: "\(t.released)")
                            LabeledContent("Decision time", value: t.medianDecisionMs.map { "\($0) ms (p90 \(t.p90DecisionMs ?? 0))" } ?? "–")
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                    }
                }
                Text("Kept on this Mac as daily counts and timings (no notification content), so these outlive the \(model.settings.retentionDays)-day history.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .frame(minWidth: 760, minHeight: 560)
        .onAppear(perform: reload)
        .onChange(of: weeksAgo) { _, _ in reload() }
    }

    private func reload() { days = model.weekStats(endingDaysAgo: weeksAgo * 7) }

    private func short(_ day: String) -> String { String(day.suffix(5)) }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "atha-stats-\(days.first?.day ?? "")-to-\(days.last?.day ?? "").json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try StatsBuilder.exportJSON(days).write(to: url)
            exportMessage = "Exported to \(url.path)"
        } catch {
            exportMessage = "Export failed: \(error.localizedDescription)"
        }
    }
}

private struct Tile: View {
    let title: String, value: String, note: String?
    init(_ title: String, _ value: String, _ note: String? = nil) { self.title = title; self.value = value; self.note = note }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit())
            if let note { Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}
