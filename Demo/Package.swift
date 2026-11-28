// swift-tools-version: 6.2
import PackageDescription

// A small SwiftUI app for trying the package by hand. Not sandboxed, so it can post key events.
//
//   swift run --package-path Demo          (uses the terminal's Accessibility permission)
//   Demo/make-app.sh                       (builds Demo/build/HumanTypingDemo.app)
let package = Package(
    name: "HumanTypingDemo",
    platforms: [.macOS("27.0")],
    dependencies: [.package(name: "HumanTyping", path: "..")],
    targets: [
        .executableTarget(
            name: "HumanTypingDemo",
            dependencies: [.product(name: "HumanTyping", package: "HumanTyping")]
        )
    ]
)
