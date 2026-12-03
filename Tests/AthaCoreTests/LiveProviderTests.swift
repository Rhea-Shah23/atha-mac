import XCTest
@testable import AthaCore

/// Real network calls. Skipped unless ATHA_LIVE_TESTS=1 (needs Ollama running and/or ANTHROPIC_API_KEY).
final class LiveProviderTests: XCTestCase {
    func liveOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ATHA_LIVE_TESTS"] == "1", "set ATHA_LIVE_TESTS=1")
    }
    let promo = NotificationItem(sourceApp: "Shopping", app: "Shopping", title: "", body: "Flash sale! 30% off sneakers ends tonight")

    func testAnthropicProviderEndToEnd() async throws {
        try liveOnly()
        let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        try XCTSkipIf(key == nil, "no ANTHROPIC_API_KEY")
        var s = AppSettings(); s.provider = .anthropic; s.classifierTimeout = 2.0
        let p = AnthropicProvider(model: s.anthropicModel, apiKey: { key })
        // Generous deadline for the network here; the app enforces 2s.
        var lenient = s; lenient.classifierTimeout = 10
        let d = await DecisionPipeline(settings: lenient, provider: p).decide(promo, context: ContextSnapshot(frontmostApp: "Xcode"))
        print("anthropic:", d.action, d.importance as Any, d.latencyMs, "ms", d.reason)
        XCTAssertEqual(d.source, .classifier, d.reason)
    }

    func testOllamaProviderEndToEnd() async throws {
        try liveOnly()
        let s = AppSettings()
        let p = OllamaProvider(baseURL: s.ollamaURL, model: s.ollamaModel)
        let d = await DecisionPipeline(settings: s, provider: p).decide(promo, context: ContextSnapshot(frontmostApp: "Xcode"))
        print("ollama:", d.action, d.importance as Any, d.latencyMs, "ms", d.reason)
        XCTAssertEqual(d.source, .classifier, d.reason)
    }
}
