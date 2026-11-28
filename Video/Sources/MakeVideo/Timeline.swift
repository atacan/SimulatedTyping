import SimulatedTyping
import SimulatedTypingTestSupport
import Synchronization

/// A moment at which the text on screen changes.
struct Key: Sendable {
    /// Seconds since the scene's typing began.
    var time: Double
    /// The text on screen from this moment on.
    var text: String
    var sound: KeySoundKind?
}

extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}

/// A typing output that notes when each key went down, on a clock that never really sleeps.
final class TimelineOutput: TypingOutput, Sendable {
    private struct State {
        var buffer: [Character] = []
        var keys: [Key] = []
    }

    private let state = Mutex(State())
    private let clock: VirtualClock
    let minimumInterval = Duration.zero

    init(clock: VirtualClock) {
        self.clock = clock
    }

    var keys: [Key] { state.withLock { $0.keys } }

    func perform(_ action: TypingAction, hold: Duration) async throws {
        let now = clock.elapsed.seconds
        state.withLock { state in
            switch action {
            case .key(let character):
                state.buffer.append(character)
                state.keys.append(Key(time: now, text: String(state.buffer), sound: KeySoundKind(for: character)))
            case .backspace:
                if !state.buffer.isEmpty { state.buffer.removeLast() }
                state.keys.append(Key(time: now, text: String(state.buffer), sound: .backspace))
            case .wait:
                break
            }
        }
        if hold > .zero { try? await clock.sleep(for: hold) }
    }

    func insertImmediately(_ text: String) async throws {
        let now = clock.elapsed.seconds
        state.withLock { state in
            state.buffer.append(contentsOf: text)
            state.keys.append(Key(time: now, text: String(state.buffer), sound: nil))
        }
    }
}

/// Runs a real `TypingSession` over the script and returns what it did and when.
func record(script: [String], gap: Duration, configuration: TypingConfiguration) async throws -> [Key] {
    let clock = VirtualClock()
    let output = TimelineOutput(clock: clock)
    let session = TypingSession(output: output, configuration: configuration, clock: clock)
    for (index, text) in script.enumerated() {
        if index > 0 { try await clock.sleep(for: gap) }
        await session.setTarget(text)
        try await session.finish()
    }
    return output.keys
}

/// Like `record(script:gap:configuration:)`, but tries seeds until the number of backspaces is in `wanted`.
func record(
    script: [String], gap: Duration, configuration: TypingConfiguration, backspaces wanted: ClosedRange<Int>
) async throws -> [Key] {
    var configuration = configuration
    for seed in UInt64(1)...500 {
        configuration.seed = seed
        let keys = try await record(script: script, gap: gap, configuration: configuration)
        if wanted.contains(keys.count(where: { $0.sound == .backspace })) { return keys }
    }
    return try await record(script: script, gap: gap, configuration: configuration)
}
