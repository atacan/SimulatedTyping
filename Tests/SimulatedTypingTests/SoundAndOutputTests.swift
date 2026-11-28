#if os(macOS)
import AppKit
import Foundation
import SimulatedTyping
import Testing

@testable import SimulatedTypingSound

@Suite struct KeySoundRecipeTests {
    @Test(arguments: KeySoundPreset.allCases, KeySoundKind.allCases)
    func rendersAudibleBoundedSamples(preset: KeySoundPreset, kind: KeySoundKind) {
        var generator = SeededGenerator(seed: 1)
        let recipe = KeySoundRecipe(preset: preset, kind: kind)
        let samples = recipe.render(sampleRate: 44_100, using: &generator)
        let peak = samples.map(abs).max() ?? 0

        #expect(samples.count == Int(recipe.duration * 44_100))
        #expect(!samples.contains { !$0.isFinite })
        #expect(peak > 0.1 && peak <= 1)
        // Starts and ends in silence, so playback never clicks.
        #expect(abs(samples.first ?? 1) < 0.01)
        #expect(abs(samples.last ?? 1) < 0.01)
    }

    @Test func variantsDiffer() {
        var generator = SeededGenerator(seed: 1)
        let recipe = KeySoundRecipe(preset: .mechanical, kind: .letter)
        let first = recipe.render(sampleRate: 44_100, using: &generator)
        let second = recipe.render(sampleRate: 44_100, using: &generator)
        #expect(first != second)
    }
}

/// Writes each preset as a WAV file for listening, when asked:
/// `SIMULATEDTYPING_RENDER_DIR=/some/folder swift test --filter KeySoundAuditionTests`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIMULATEDTYPING_RENDER_DIR"] != nil))
struct KeySoundAuditionTests {
    @Test(arguments: KeySoundPreset.allCases)
    func writesAuditionFile(preset: KeySoundPreset) throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SIMULATEDTYPING_RENDER_DIR"] ?? ".")
        let sampleRate = 44_100.0
        var generator = SeededGenerator(seed: 7)
        var variants: [KeySoundKind: [[Float]]] = [:]
        for kind in KeySoundKind.allCases {
            let recipe = KeySoundRecipe(preset: preset, kind: kind)
            variants[kind] = (0..<6).map { _ in recipe.render(sampleRate: sampleRate, using: &generator) }
        }

        // Single keys first, slowly, then a few lines at a human pace.
        var score: [(KeySoundKind, Double)] = []
        var time = 0.2
        for kind in [KeySoundKind.letter, .letter, .letter, .space, .backspace, .modifier, .returnKey] {
            score.append((kind, time))
            time += 0.6
        }
        time += 0.8
        for character in "The quick brown fox jumps over the lazy dog.\nPack my box with fiive\u{8} dozen liquor jugs.\n" {
            let kind: KeySoundKind = switch character {
            case " ": .space
            case "\n": .returnKey
            case "\u{8}": .backspace
            default: .letter
            }
            score.append((kind, time))
            time += Double.random(in: 0.09...0.19, using: &generator) + (kind == .returnKey ? 0.7 : 0)
        }

        var mix = [Float](repeating: 0, count: Int((time + 1.5) * sampleRate))
        for (kind, at) in score {
            guard let samples = variants[kind]?.randomElement(using: &generator) else { continue }
            let start = Int(at * sampleRate)
            for (offset, sample) in samples.enumerated() where start + offset < mix.count {
                mix[start + offset] += sample
            }
        }

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let byteCount = UInt32(mix.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + byteCount)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate) * 2); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(byteCount)
        for sample in mix { append(Int16(max(-1, min(1, sample)) * 32_767)) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("\(preset.rawValue).wav"))
    }
}

/// Uses the real audio device, so it only runs when asked: `SIMULATEDTYPING_AUDIO_TESTS=1 swift test`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIMULATEDTYPING_AUDIO_TESTS"] != nil))
struct KeySoundPlayerTests {
    @Test func engineStartsOnDemandAndStopsWhenIdle() async throws {
        let player = SynthesizedKeySoundPlayer(preset: .mechanical, volume: 0.2, idleTimeout: 0.4)
        #expect(!player.isEngineRunning)
        for kind in [KeySoundKind.letter, .letter, .space, .backspace, .returnKey] {
            player.play(kind)
            try await Task.sleep(for: .milliseconds(40))
        }
        #expect(player.isEngineRunning)
        try await Task.sleep(for: .milliseconds(900))
        #expect(!player.isEngineRunning)

        player.isMuted = true
        player.play(.letter)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!player.isEngineRunning)
    }
}

@MainActor
@Suite struct TextInputOutputTests {
    @Test func typesIntoATextView() async throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let session = TypingSession.inApp(
            client: textView,
            configuration: .init(speed: .custom(wpm: 6000, variability: 0.2), accuracy: 0.8, seed: 3)
        )
        let text = "Their friend received it.\nSecond line, with é and 👍."
        try await session.type(text)
        #expect(textView.string == text)
    }

    @Test func followsStreamedRevisions() async throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let session = TypingSession.inApp(
            client: textView, configuration: .init(speed: .custom(wpm: 6000, variability: 0.2), seed: 3)
        )
        for partial in ["I scream", "Ice cream is grey", "Ice cream is great 🍦"] {
            await session.setTarget(partial)
            try await session.finish()
            #expect(textView.string == partial)
        }
    }

    @Test func flushInsertsEverything() async throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let session = TypingSession.inApp(client: textView, configuration: .init(speed: .realistic, seed: 3))
        let text = String(repeating: "The quick brown fox. ", count: 20)
        await session.setTarget(text)
        try await session.flush()
        #expect(textView.string == text)
    }
}
#endif
