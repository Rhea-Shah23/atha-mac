import XCTest
@testable import AthaCore

final class ContextEvaluatorTests: XCTestCase {
    typealias W = RawContextSignals.Window
    typealias D = RawContextSignals.Display

    func eval(_ s: RawContextSignals, external: Bool = false) -> ContextSnapshot {
        ContextEvaluator.evaluate(s, externalDisplayMeansPresenting: external)
    }

    func testIdleIsNormal() {
        let c = eval(RawContextSignals(frontmostBundleID: "com.apple.dt.Xcode", frontmostAppName: "Xcode",
                                       frontmostWindowTitle: "AppModel.swift", runningBundleIDs: ["us.zoom.xos"],
                                       windows: [W(bundleID: "us.zoom.xos", appName: "zoom.us", title: "Zoom Workplace")]))
        XCTAssertEqual(c.mode, .normal)
        XCTAssertNil(c.meetingApp)
        XCTAssertEqual(c.frontmostApp, "Xcode")
    }

    func testZoomMeetingWindow() {
        let c = eval(RawContextSignals(windows: [W(bundleID: "us.zoom.xos", appName: "zoom.us", title: "Zoom Meeting")]))
        XCTAssertEqual(c.meetingApp, "Zoom"); XCTAssertEqual(c.mode, .meeting)
    }

    func testTeamsCallAndNonCallWindows() {
        XCTAssertEqual(eval(RawContextSignals(windows: [W(bundleID: "com.microsoft.teams2", appName: "Microsoft Teams",
                                                          title: "Call with Dana | Microsoft Teams")])).meetingApp, "Microsoft Teams")
        XCTAssertNil(eval(RawContextSignals(windows: [W(bundleID: "com.microsoft.teams2", appName: "Microsoft Teams",
                                                        title: "Chat | Microsoft Teams")])).meetingApp)
        XCTAssertNil(eval(RawContextSignals(windows: [W(bundleID: "com.microsoft.teams2", appName: "Microsoft Teams",
                                                        title: "Calendar | Microsoft Teams")])).meetingApp)
    }

    func testGoogleMeetInBrowser() {
        let c = eval(RawContextSignals(windows: [W(bundleID: "com.google.Chrome", appName: "Google Chrome", title: "Meet - abc-defg-hij")]))
        XCTAssertEqual(c.meetingApp, "Google Meet (Google Chrome)")
        XCTAssertNil(eval(RawContextSignals(windows: [W(bundleID: "com.google.Chrome", appName: "Google Chrome", title: "Google Meet")])).meetingApp,
                     "the Meet landing page is not a meeting")
        XCTAssertNil(eval(RawContextSignals(windows: [W(bundleID: "com.apple.dt.Xcode", appName: "Xcode", title: "Meet - notes.swift")])).meetingApp,
                     "only browsers count")
    }

    func testMicPlusRunningMeetingApp() {
        XCTAssertEqual(eval(RawContextSignals(runningBundleIDs: ["com.apple.FaceTime"], micInUse: true)).meetingApp, "FaceTime")
        XCTAssertNil(eval(RawContextSignals(runningBundleIDs: ["com.apple.FaceTime"], micInUse: false)).meetingApp)
        XCTAssertNil(eval(RawContextSignals(runningBundleIDs: ["com.apple.Music"], micInUse: true)).meetingApp)
    }

    func testMirroringIsPresenting() {
        let c = eval(RawContextSignals(displays: [D(isBuiltin: true, inMirrorSet: true), D(isBuiltin: false, inMirrorSet: true)]))
        XCTAssertTrue(c.mirrored); XCTAssertEqual(c.mode, .presenting)
        XCTAssertEqual(c.presentingReason, "display mirroring is on")
    }

    func testExternalDisplayOnlyWhenOptedIn() {
        let s = RawContextSignals(displays: [D(isBuiltin: true, inMirrorSet: false), D(isBuiltin: false, inMirrorSet: false)])
        XCTAssertEqual(eval(s).externalDisplays, 1)
        XCTAssertEqual(eval(s).mode, .normal)
        XCTAssertEqual(eval(s, external: true).mode, .presenting)
    }

    func testKeynoteAndPowerPoint() {
        XCTAssertEqual(eval(RawContextSignals(frontmostBundleID: ContextEvaluator.keynote, frontmostWindowCoversScreen: true)).mode, .presenting)
        XCTAssertEqual(eval(RawContextSignals(frontmostBundleID: ContextEvaluator.keynote, frontmostWindowCoversScreen: false)).mode, .normal)
        XCTAssertEqual(eval(RawContextSignals(windows: [W(bundleID: ContextEvaluator.powerpoint, appName: "PowerPoint",
                                                          title: "PowerPoint Slide Show - [Q3.pptx]")])).presentingReason,
                       "PowerPoint slide show")
    }

    func testScreenSharingBeatsMeetingInMode() {
        let c = eval(RawContextSignals(windows: [
            W(bundleID: "us.zoom.xos", appName: "zoom.us", title: "Zoom Meeting"),
            W(bundleID: "us.zoom.xos", appName: "zoom.us", title: "zoom share toolbar window"),
        ]))
        XCTAssertEqual(c.meetingApp, "Zoom")
        XCTAssertNotNil(c.screenSharingReason)
        XCTAssertEqual(c.mode, .presenting)
        XCTAssertNotNil(eval(RawContextSignals(windows: [W(bundleID: "com.google.Chrome", appName: "Google Chrome",
                                                           title: "meet.google.com is sharing your screen.")])).screenSharingReason)
    }

    func testPromptDescription() {
        let c = ContextSnapshot(frontmostApp: "Zoom", windowTitle: "Zoom Meeting", meetingApp: "Zoom")
        XCTAssertTrue(c.promptDescription.contains("Mode: meeting"))
        XCTAssertTrue(c.promptDescription.contains("In a meeting (Zoom)"))
    }
}
