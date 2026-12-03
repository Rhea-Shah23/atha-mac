import AthaCore
import Charts
import SwiftUI

/// Live timeline of the focus score and the raw signals behind it (in-memory, last two hours).
struct SignalsView: View {
    @ObservedObject var model: AppModel
    @State private var minutes = 30
    @State private var points: [ActivitySampler.TimelinePoint] = []
    private let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("State: \(model.focus.state.label)").font(.headline)
                Text(String(format: "score %.2f (raw %.2f)", model.focus.score, model.focus.raw)).monospacedDigit()
                if model.focus.candidate != model.focus.state {
                    Text("→ \(model.focus.candidate.label) pending").foregroundStyle(.orange)
                }
                Spacer()
                Picker("Window", selection: $minutes) {
                    Text("10 min").tag(10); Text("30 min").tag(30); Text("2 h").tag(120)
                }
                .pickerStyle(.segmented).frame(width: 220)
            }

            GroupBox("Focus score") {
                Chart {
                    ForEach(points) { p in
                        LineMark(x: .value("Time", p.sample.time), y: .value("Score", p.estimate.score), series: .value("Series", "smoothed"))
                            .foregroundStyle(by: .value("Series", "smoothed"))
                        LineMark(x: .value("Time", p.sample.time), y: .value("Score", p.estimate.raw), series: .value("Series", "raw"))
                            .foregroundStyle(by: .value("Series", "raw"))
                            .opacity(0.4)
                    }
                    RuleMark(y: .value("High", model.settings.thresholds.highScoreAbove)).lineStyle(StrokeStyle(dash: [4])).foregroundStyle(.purple.opacity(0.5))
                    RuleMark(y: .value("Low", model.settings.thresholds.lowScoreBelow)).lineStyle(StrokeStyle(dash: [4])).foregroundStyle(.green.opacity(0.5))
                }
                .chartYScale(domain: 0...1)
                .frame(height: 170)
            }

            GroupBox("State") {
                Chart(points) { p in
                    PointMark(x: .value("Time", p.sample.time), y: .value("State", p.estimate.state.label))
                        .foregroundStyle(by: .value("State", p.estimate.state.label))
                        .symbolSize(12)
                }
                .chartLegend(.hidden)
                .frame(height: 110)
            }

            GroupBox("Input and switching") {
                Chart {
                    ForEach(points) { p in
                        if let f = p.estimate.features {
                            LineMark(x: .value("Time", p.sample.time), y: .value("Value", f.typingRatio), series: .value("Signal", "typing share"))
                                .foregroundStyle(by: .value("Signal", "typing share"))
                            LineMark(x: .value("Time", p.sample.time), y: .value("Value", min(1, f.switchesPerMinute / FocusScoring.switchesForFullPenalty)), series: .value("Signal", "switching"))
                                .foregroundStyle(by: .value("Signal", "switching"))
                            LineMark(x: .value("Time", p.sample.time), y: .value("Value", min(1, f.dwellSeconds / FocusScoring.rampSeconds)), series: .value("Signal", "ramp"))
                                .foregroundStyle(by: .value("Signal", "ramp"))
                        }
                    }
                }
                .chartYScale(domain: 0...1)
                .frame(height: 130)
            }

            GroupBox("Latest samples") {
                Table(points.suffix(40).reversed()) {
                    TableColumn("Time") { p in Text(p.sample.time, format: .dateTime.hour().minute().second()).monospacedDigit() }
                        .width(70)
                    TableColumn("App") { p in Text("\(p.sample.frontmostName ?? "?") · \(p.sample.appCategory.rawValue)") }
                    TableColumn("Tab") { p in
                        Text(p.sample.privateWindow ? "private (ignored)" : p.sample.tabDomain.map { "\($0) · \(p.sample.tabCategory?.rawValue ?? "?")" } ?? "–")
                    }
                    TableColumn("Input") { p in
                        Text("\(p.sample.typed ? "type " : "")\(p.sample.scrolled ? "scroll " : "")\(p.sample.clicked ? "click " : "")idle \(Int(p.sample.secondsSinceInput))s")
                    }
                    TableColumn("Meeting") { p in Text(p.sample.meetingSignal ?? "–") }
                    TableColumn("State") { p in Text(String(format: "%@ %.2f", p.estimate.state.rawValue, p.estimate.score)).monospacedDigit() }
                }
                .frame(minHeight: 160)
            }
            Text("Only timing, categories and domains are sampled: never keystrokes, URLs, titles or page content. Kept in memory for two hours.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(minWidth: 820, minHeight: 600)
        .onAppear(perform: reload)
        .onReceive(refresh) { _ in reload() }
        .onChange(of: minutes) { _, _ in reload() }
    }

    private func reload() {
        let cutoff = Date().addingTimeInterval(-Double(minutes) * 60)
        points = model.sampler.timeline.filter { $0.sample.time >= cutoff }
    }
}
