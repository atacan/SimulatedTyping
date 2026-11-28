// swift-tools-version: 6.2
import PackageDescription

// A small SwiftUI app for trying the package by hand. Not sandboxed, so it can post key events.
//
//   swift run --package-path Demo          (uses the terminal's Accessibility permission)
//   Demo/make-app.sh                       (builds Demo/build/SimulatedTypingDemo.app)
let package = Package(
    name: "SimulatedTypingDemo",
    platforms: [.macOS("27.0")],
    dependencies: [.package(name: "SimulatedTyping", path: "..")],
    targets: [
        .executableTarget(
            name: "SimulatedTypingDemo",
            dependencies: [.product(name: "SimulatedTyping", package: "SimulatedTyping")]
        )
    ]
)
