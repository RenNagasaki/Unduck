// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The Info.plist carries the bundle ID (used to exclude our own processes from the taps) and the
// NSAudioCaptureUsageDescription that process taps require.
let infoPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Support/Info.plist").path

let package = Package(
    name: "unduck",
    defaultLocalization: "en",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "DuckingCore", resources: [.process("Resources")]),
        .executableTarget(
            name: "unduck",
            dependencies: ["DuckingCore"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                           "-Xlinker", "__info_plist", "-Xlinker", infoPlist])]
        ),
        .testTarget(name: "DuckingCoreTests", dependencies: ["DuckingCore"]),
    ],
    swiftLanguageModes: [.v5]
)
