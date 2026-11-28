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
