import AppKit
import SimulatedTyping

/// The colours and typeface of one scene.
@MainActor
struct Theme {
    var background: NSColor
    var foreground: NSColor
    var dim: NSColor
    var accent: NSColor
    var font: NSFont

    private static func color(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        )
    }

    static let dark = Theme(
        background: color(0x0E1116), foreground: color(0xE6EDF3), dim: color(0x7D8590), accent: color(0x58A6FF),
        font: .systemFont(ofSize: 30)
    )
    static let terminal = Theme(
        background: color(0x101412), foreground: color(0xD8E6DC), dim: color(0x74857A), accent: color(0x3FB950),
        font: .monospacedSystemFont(ofSize: 27, weight: .regular)
    )
    static let paper = Theme(
        background: color(0xF3EEDF), foreground: color(0x2B2622), dim: color(0x8A8172), accent: color(0xB5482F),
        font: NSFont(name: "AmericanTypewriter", size: 30) ?? .userFixedPitchFont(ofSize: 30) ?? .systemFont(ofSize: 30)
    )
}

/// One part of the video: a caption, a sound, and the text to type.
@MainActor
struct Scene {
    var caption: String
    /// The line of API that produces what the scene shows.
    var code: String
    var preset: KeySoundPreset
    var soundName: String
    var theme: Theme
    var configuration: TypingConfiguration
    /// One text to type, or the successive partial transcripts of a dictation.
    var script: [String]
    /// Time between two partial transcripts, once typing has caught up.
    var gap: Duration = .milliseconds(650)
    /// How many backspaces the scene should contain. A seed is searched for that gives as many.
    var backspaces: ClosedRange<Int>?
    /// Silence after the last key, in seconds.
    var tail = 1.3
}

@MainActor
let storyboard: [Scene] = [
    Scene(
        caption: "Text that is typed, not pasted",
        code: "try await session.type(text)",
        preset: .softLaptop, soundName: "soft laptop", theme: .dark,
        configuration: .init(speed: .custom(wpm: 95, variability: 0.28), seed: 4),
        script: ["Hello! This was not pasted.\nIt was typed, one key at a time, with a human rhythm."]
    ),
    Scene(
        caption: "Optional typos, always corrected",
        code: "TypingConfiguration(accuracy: 0.9)",
        preset: .mechanical, soundName: "mechanical", theme: .terminal,
        configuration: .init(speed: .custom(wpm: 95, variability: 0.28), accuracy: 0.9),
        script: ["Nobody types perfectly. Mistakes happen and they get fixed."],
        backspaces: 3...7
    ),
    Scene(
        caption: "Live dictation: partial transcripts, revised in place",
        code: "await session.setTarget(partialTranscript)",
        preset: .softLaptop, soundName: "soft laptop", theme: .dark,
        configuration: .init(speed: .custom(wpm: 240, variability: 0.22), seed: 2),
        script: [
            "I scream",
            "Ice cream is",
            "Ice cream is grey",
            "Ice cream is great, especially",
            "Ice cream is great, especially in summer.",
        ]
    ),
    Scene(
        caption: "Synthesized key sounds, no audio files",
        code: "SynthesizedKeySoundPlayer(preset: .typewriter)",
        preset: .typewriter, soundName: "typewriter", theme: .paper,
        configuration: .init(speed: .custom(wpm: 70, variability: 0.28), seed: 9),
        script: ["Dear reader,\nevery sound you hear\nis made in code.\n"],
        tail: 1.8
    ),
]
