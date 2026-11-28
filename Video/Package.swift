// swift-tools-version: 6.2
import PackageDescription

// Renders the demo video of the package: no screen recording, no permissions.
//
//   swift run --package-path Video          (writes Video/build/demo.mp4 and demo.gif)
let package = Package(
    name: "SimulatedTypingVideo",
    platforms: [.macOS("27.0")],
    dependencies: [.package(name: "SimulatedTyping", path: "..")],
    targets: [
        .executableTarget(
            name: "MakeVideo",
            dependencies: [
                .product(name: "SimulatedTyping", package: "SimulatedTyping"),
                .product(name: "SimulatedTypingTestSupport", package: "SimulatedTyping"),
            ]
        )
    ]
)
