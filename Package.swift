// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VoiceInput",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "VoiceInputCore",
            path: "Sources/VoiceInputCore",
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("Carbon"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
            ]
        ),
        .executableTarget(
            name: "VoiceInput",
            dependencies: ["VoiceInputCore"],
            path: "Sources/VoiceInput"
        ),
        .executableTarget(
            name: "VoiceInputTests",
            dependencies: ["VoiceInputCore"],
            path: "Tests/VoiceInputTests"
        ),
    ]
)
