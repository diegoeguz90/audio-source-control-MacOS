// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AudioSourceControl",
    platforms: [
        .macOS("14.4")
    ],
    products: [
        .executable(
            name: "AudioSourceControl",
            targets: ["AudioSourceControl"]
        )
    ],
    targets: [
        .target(
            name: "CAudioAtomics",
            path: "Sources/CAudioAtomics",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "AudioSourceControl",
            dependencies: ["CAudioAtomics"],
            path: "Sources/AudioSourceControl",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "AudioSourceControlTests",
            dependencies: ["AudioSourceControl", "CAudioAtomics"],
            path: "Tests/AudioSourceControlTests"
        )
    ]
)
