import Foundation

/// Local model through Ollama's /api/chat. Default provider: nothing leaves the machine.
public final class OllamaProvider: ClassifierProvider, @unchecked Sendable {
    public let name = "ollama"
    public let model: String
    let baseURL: URL
    let session: URLSession
    private let lock = NSLock()
    private var visionSupport: Bool?

    public init(baseURL: String, model: String, session: URLSession = .shared) {
        self.baseURL = URL(string: baseURL) ?? URL(string: "http://localhost:11434")!
        self.model = model
        self.session = session
    }

    public func complete(system: String, user: String, image: Data?, jsonSchema: [String: Any]?,
                         timeout: TimeInterval) async throws -> String {
        var userMsg: [String: Any] = ["role": "user", "content": user]
        if let image, await supportsVision() { userMsg["images"] = [image.base64EncodedString()] }
        var body: [String: Any] = [
            "model": model, "stream": false, "keep_alive": "1h",
            "messages": [["role": "system", "content": system], userMsg],
            "options": ["temperature": 0],
        ]
        if let jsonSchema { body["format"] = jsonSchema }
        let json = try await post("api/chat", body, timeout: timeout)
        guard let msg = json["message"] as? [String: Any], let content = msg["content"] as? String else {
            throw ClassifierError.badResponse("no message.content")
        }
        return content
    }

    /// Loads the model into memory so the first real notification does not pay the ~2-3s cold start.
    public func warmUp() async {
        _ = try? await post("api/chat", ["model": model, "messages": [], "keep_alive": "1h"], timeout: 30)
    }

    /// Text-only models reject or ignore images; ask Ollama once per model.
    func supportsVision() async -> Bool {
        if let v = lock.withLock({ visionSupport }) { return v }
        let caps = (try? await post("api/show", ["model": model], timeout: 2))?["capabilities"] as? [String] ?? []
        let v = caps.contains("vision")
        lock.withLock { visionSupport = v }
        return v
    }

    func post(_ path: String, _ body: [String: Any], timeout: TimeInterval) async throws -> [String: Any] {
        var req = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ClassifierError.http(code, String(decoding: data, as: UTF8.self)) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClassifierError.badResponse("not a JSON object")
        }
        return obj
    }
}

/// Anthropic Messages API. Off by default; screenshots are only attached when the user allows remote screenshots.
public final class AnthropicProvider: ClassifierProvider, @unchecked Sendable {
    public let name = "anthropic"
    public let model: String
    let apiKey: () -> String?
    let session: URLSession
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    public init(model: String, apiKey: @escaping () -> String?, session: URLSession = .shared) {
        self.model = model
        self.apiKey = apiKey
        self.session = session
    }

    public func complete(system: String, user: String, image: Data?, jsonSchema: [String: Any]?,
                         timeout: TimeInterval) async throws -> String {
        guard let key = apiKey(), !key.isEmpty else { throw ClassifierError.missingAPIKey }
        var content: [[String: Any]] = []
        if let image {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]])
        }
        content.append(["type": "text", "text": user])
        let body: [String: Any] = [
            "model": model, "max_tokens": 200, "system": system,
            "messages": [["role": "user", "content": content]],
        ]
        var req = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ClassifierError.http(code, String(decoding: data, as: UTF8.self)) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let blocks = obj["content"] as? [[String: Any]]
        else { throw ClassifierError.badResponse("no content blocks") }
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        guard !text.isEmpty else { throw ClassifierError.badResponse("empty text") }
        return text
    }
}
