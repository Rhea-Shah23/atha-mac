import Foundation

public struct ClassifierOutput: Equatable, Sendable {
    public var action: Action
    public var importance: Int
    public var reason: String
    /// Optional field; anything other than JSON true counts as false.
    public var related: Bool = false
}

public enum ClassifierParseError: Error, Equatable, CustomStringConvertible {
    case notJSONObject
    case missingField(String)
    case invalidField(String)

    public var description: String {
        switch self {
        case .notJSONObject: return "response is not a JSON object"
        case .missingField(let f): return "missing field \"\(f)\""
        case .invalidField(let f): return "invalid value for \"\(f)\""
        }
    }
}

/// Validates the classifier's reply against
/// `{"action": "show"|"hold", "importance": 0-10, "reason": "<one sentence>"}` plus the optional
/// `"related_to_current_task": bool`.
/// Anything that does not validate throws, and the pipeline then defaults to SHOW.
public enum ClassifierOutputParser {
    public static func parse(_ raw: String) throws -> ClassifierOutput {
        let text = stripCodeFence(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        else { throw ClassifierParseError.notJSONObject }

        guard let actionRaw = obj["action"] else { throw ClassifierParseError.missingField("action") }
        guard let actionStr = actionRaw as? String,
              let action = Action(rawValue: actionStr.lowercased().trimmingCharacters(in: .whitespaces))
        else { throw ClassifierParseError.invalidField("action") }

        guard let impRaw = obj["importance"] else { throw ClassifierParseError.missingField("importance") }
        // Accept 7 or 7.0, reject 7.5, "7", true, and out-of-range values.
        guard let num = impRaw as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID(),
              num.doubleValue.rounded() == num.doubleValue, (0...10).contains(num.intValue)
        else { throw ClassifierParseError.invalidField("importance") }

        guard let reasonRaw = obj["reason"] else { throw ClassifierParseError.missingField("reason") }
        guard let reason = (reasonRaw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty
        else { throw ClassifierParseError.invalidField("reason") }

        let related = (obj["related_to_current_task"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } ?? false
        return ClassifierOutput(action: action, importance: num.intValue, reason: String(reason.prefix(300)), related: related)
    }

    /// Small models sometimes wrap JSON in ``` fences despite instructions; that is the only leniency.
    static func stripCodeFence(_ s: String) -> String {
        guard s.hasPrefix("```") else { return s }
        var lines = s.components(separatedBy: "\n")
        lines.removeFirst()
        if lines.last?.trimmingCharacters(in: .whitespaces) == "```" { lines.removeLast() }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
