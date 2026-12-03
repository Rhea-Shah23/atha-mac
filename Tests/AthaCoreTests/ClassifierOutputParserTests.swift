import XCTest
@testable import AthaCore

final class ClassifierOutputParserTests: XCTestCase {
    func testValidHold() throws {
        let out = try ClassifierOutputParser.parse(#"{"action":"hold","importance":2,"reason":"Promotional email."}"#)
        XCTAssertEqual(out, ClassifierOutput(action: .hold, importance: 2, reason: "Promotional email."))
    }

    func testValidShowWithWhitespaceAndCaseInsensitiveAction() throws {
        let out = try ClassifierOutputParser.parse("  \n{\"action\": \"SHOW\", \"importance\": 9, \"reason\": \" 2FA code \"}\n")
        XCTAssertEqual(out.action, .show)
        XCTAssertEqual(out.importance, 9)
        XCTAssertEqual(out.reason, "2FA code")
    }

    func testIntegralFloatImportanceAccepted() throws {
        XCTAssertEqual(try ClassifierOutputParser.parse(#"{"action":"hold","importance":3.0,"reason":"x"}"#).importance, 3)
    }

    func testCodeFenceStripped() throws {
        let raw = "```json\n{\"action\":\"hold\",\"importance\":1,\"reason\":\"Newsletter\"}\n```"
        XCTAssertEqual(try ClassifierOutputParser.parse(raw).action, .hold)
    }

    func testExtraKeysIgnored() throws {
        XCTAssertEqual(try ClassifierOutputParser.parse(#"{"action":"show","importance":5,"reason":"x","confidence":0.9}"#).action, .show)
    }

    func testRejections() {
        let cases: [(String, ClassifierParseError)] = [
            ("", .notJSONObject),
            ("not json", .notJSONObject),
            ("Sure! {\"action\":\"hold\",\"importance\":1,\"reason\":\"x\"}", .notJSONObject),
            ("[1,2]", .notJSONObject),
            (#"{"importance":1,"reason":"x"}"#, .missingField("action")),
            (#"{"action":"maybe","importance":1,"reason":"x"}"#, .invalidField("action")),
            (#"{"action":1,"importance":1,"reason":"x"}"#, .invalidField("action")),
            (#"{"action":"hold","reason":"x"}"#, .missingField("importance")),
            (#"{"action":"hold","importance":11,"reason":"x"}"#, .invalidField("importance")),
            (#"{"action":"hold","importance":-1,"reason":"x"}"#, .invalidField("importance")),
            (#"{"action":"hold","importance":2.5,"reason":"x"}"#, .invalidField("importance")),
            (#"{"action":"hold","importance":"3","reason":"x"}"#, .invalidField("importance")),
            (#"{"action":"hold","importance":true,"reason":"x"}"#, .invalidField("importance")),
            (#"{"action":"hold","importance":3}"#, .missingField("reason")),
            (#"{"action":"hold","importance":3,"reason":"   "}"#, .invalidField("reason")),
            (#"{"action":"hold","importance":3,"reason":null}"#, .invalidField("reason")),
        ]
        for (raw, expected) in cases {
            XCTAssertThrowsError(try ClassifierOutputParser.parse(raw), raw) { error in
                XCTAssertEqual(error as? ClassifierParseError, expected, raw)
            }
        }
    }

    func testLongReasonTruncated() throws {
        let reason = String(repeating: "a", count: 1000)
        XCTAssertEqual(try ClassifierOutputParser.parse(#"{"action":"hold","importance":3,"reason":"\#(reason)"}"#).reason.count, 300)
    }
}
