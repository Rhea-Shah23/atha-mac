// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Atha",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure, testable logic: parsing, rules, pipeline, classifiers, context evaluation, storage.
        .target(name: "AthaCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        // The menu bar app: AX observer, system context probes, SwiftUI.
        .executableTarget(name: "Atha", dependencies: ["AthaCore"]),
        .testTarget(name: "AthaCoreTests", dependencies: ["AthaCore"], resources: [.copy("Fixtures")]),
    ]
)
