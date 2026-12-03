import Foundation

/// Plain-text debug log plus a JSON-lines decision audit log, both under ~/Library/Logs/Atha.
/// Logs hold counts, timing and decisions only: never notification text, window titles, URLs or keystrokes.
/// Notification content lives only in the SQLite database (for the Review window) under the retention limit.
public final class AthaLog: @unchecked Sendable {
    public static let shared = AthaLog()
    public let directory: URL
    private let queue = DispatchQueue(label: "com.atha.mac.log")
    private let debugHandle: FileHandle?
    private let decisionHandle: FileHandle?
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Atha")) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        debugHandle = Self.open(directory.appendingPathComponent("atha.log"))
        decisionHandle = Self.open(directory.appendingPathComponent("decisions.jsonl"))
    }

    private static func open(_ url: URL) -> FileHandle? {
        // Keep logs bounded: start over past 5 MB.
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 5_000_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        let h = try? FileHandle(forWritingTo: url)
        _ = try? h?.seekToEnd()
        return h
    }

    public func debug(_ message: String) {
        let line = "\(stamp.string(from: Date())) \(message)\n"
        queue.async { [debugHandle] in debugHandle?.write(Data(line.utf8)) }
        #if DEBUG
        FileHandle.standardError.write(Data(line.utf8))
        #endif
    }

    public func decision(_ n: NotificationItem, _ d: Decision, context: ContextSnapshot?, dismissed: Bool?, totalMs: Int? = nil,
                         mode: OperatingMode? = nil) {
        var obj: [String: Any] = [
            "ts": stamp.string(from: Date()), "id": n.id.uuidString, "app": n.app, "source_app": n.sourceApp,
            "text_chars": n.title.count + n.subtitle.count + n.body.count,
            "action": d.action.rawValue, "source": d.source.rawValue, "latency_ms": d.latencyMs,
        ]
        if let i = d.importance { obj["importance"] = i }
        if let st = d.focusState { obj["state"] = st.rawValue }
        if let sc = d.focusScore { obj["focus_score"] = (sc * 100).rounded() / 100 }
        if let th = d.threshold { obj["threshold"] = th }
        if d.related { obj["related"] = true }
        if let p = d.provider { obj["provider"] = p }
        if let m = d.model { obj["model"] = m }
        if let c = context { obj["context_mode"] = c.mode.rawValue; obj["frontmost"] = c.frontmostApp ?? "" }
        if let dismissed { obj["dismissed"] = dismissed }
        if let totalMs { obj["detect_to_done_ms"] = totalMs }
        if let mode { obj["mode"] = mode.rawValue }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return }
        queue.async { [decisionHandle] in decisionHandle?.write(data + Data("\n".utf8)) }
    }
}
