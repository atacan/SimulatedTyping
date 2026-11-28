// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SimulatedTyping",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "SimulatedTyping", targets: ["SimulatedTyping"]),
        .library(name: "SimulatedTypingCore", targets: ["SimulatedTypingCore"]),
        .library(name: "SimulatedTypingTestSupport", targets: ["SimulatedTypingTestSupport"]),
    ],
    targets: [
        // Pure Swift: planner, timing, typos, stream reconciler, session and the protocols
        // the platform modules implement. Builds on Linux.
        .target(name: "SimulatedTypingCore"),
        // Keyboard layout map (Carbon TIS / UCKeyTranslate). macOS only.
        .target(name: "SimulatedTypingLayout", dependencies: ["SimulatedTypingCore"]),
        // CGEvent and NSTextInputClient outputs. macOS only.
        .target(name: "SimulatedTypingOutput", dependencies: ["SimulatedTypingCore", "SimulatedTypingLayout"]),
        // AVAudioEngine key sound synthesizer. macOS only.
        .target(name: "SimulatedTypingSound", dependencies: ["SimulatedTypingCore"]),
        // Umbrella: re-exports everything and adds system-wide conveniences.
        .target(
            name: "SimulatedTyping",
            dependencies: ["SimulatedTypingCore", "SimulatedTypingLayout", "SimulatedTypingOutput", "SimulatedTypingSound"]
        ),
        .target(name: "SimulatedTypingTestSupport", dependencies: ["SimulatedTypingCore"]),
        .testTarget(
            name: "SimulatedTypingCoreTests",
            dependencies: ["SimulatedTypingCore", "SimulatedTypingTestSupport"]
        ),
        .testTarget(
            name: "SimulatedTypingTests",
            dependencies: ["SimulatedTyping", "SimulatedTypingTestSupport"]
        ),
    ]
)
