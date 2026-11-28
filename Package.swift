// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HumanTyping",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "HumanTyping", targets: ["HumanTyping"]),
        .library(name: "HumanTypingCore", targets: ["HumanTypingCore"]),
        .library(name: "HumanTypingTestSupport", targets: ["HumanTypingTestSupport"]),
    ],
    targets: [
        // Pure Swift: planner, timing, typos, stream reconciler, session and the protocols
        // the platform modules implement. Builds on Linux.
        .target(name: "HumanTypingCore"),
        // Keyboard layout map (Carbon TIS / UCKeyTranslate). macOS only.
        .target(name: "HumanTypingLayout", dependencies: ["HumanTypingCore"]),
        // CGEvent and NSTextInputClient outputs. macOS only.
        .target(name: "HumanTypingOutput", dependencies: ["HumanTypingCore", "HumanTypingLayout"]),
        // AVAudioEngine key sound synthesizer. macOS only.
        .target(name: "HumanTypingSound", dependencies: ["HumanTypingCore"]),
        // Umbrella: re-exports everything and adds system-wide conveniences.
        .target(
            name: "HumanTyping",
            dependencies: ["HumanTypingCore", "HumanTypingLayout", "HumanTypingOutput", "HumanTypingSound"]
        ),
        .target(name: "HumanTypingTestSupport", dependencies: ["HumanTypingCore"]),
        .testTarget(
            name: "HumanTypingCoreTests",
            dependencies: ["HumanTypingCore", "HumanTypingTestSupport"]
        ),
        .testTarget(
            name: "HumanTypingTests",
            dependencies: ["HumanTyping", "HumanTypingTestSupport"]
        ),
    ]
)
