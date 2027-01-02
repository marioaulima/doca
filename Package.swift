// swift-tools-version: 6.2
//
// Runs the tests for Doca's pure logic with `swift test`, without launching
// the dock. The app itself is built from Docky.xcodeproj, which compiles the
// same files through its synchronized `Docky` folder.

import PackageDescription

let package = Package(
    name: "DocaCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "DocaCore",
            path: "Docky/Doca/Core",
            swiftSettings: [
                .swiftLanguageMode(.v5),
                // Same default as the app target, so a type that forgets
                // `nonisolated` behaves the same way in both.
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(
            name: "DocaCoreTests",
            dependencies: ["DocaCore"],
            path: "Tests/DocaCoreTests"
        ),
    ]
)
