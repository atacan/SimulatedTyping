import SimulatedTypingCore
import Synchronization

/// A ``TypingOutput`` that types into memory and remembers everything it was asked to do.
public final class RecordingOutput: TypingOutput, Sendable {
    public enum Record: Sendable, Equatable {
        case action(TypingAction, hold: Duration)
        case immediate(String)
    }

    /// Called before each key press or backspace with its index among all records so far.
    /// Use it to pause, cancel or change the target at an exact point.
    public typealias Hook = @Sendable (_ index: Int, _ action: TypingAction) async -> Void

    private struct State {
        var buffer: [Character]
        var records: [Record] = []
        var hook: Hook?
        var failure: (index: Int, error: any Error)?
        var prepareError: (any Error)?
    }

    private let state: Mutex<State>
    private let clock: (any Clock<Duration>)?
    public let minimumInterval: Duration

    /// - Parameters:
    ///   - text: Text already in the buffer.
    ///   - clock: If given, key holds are slept on this clock, so virtual time includes them.
    public init(text: String = "", minimumInterval: Duration = .zero, clock: (any Clock<Duration>)? = nil) {
        self.state = Mutex(State(buffer: Array(text)))
        self.minimumInterval = minimumInterval
        self.clock = clock
    }

    /// The text in the buffer.
    public var text: String { state.withLock { String($0.buffer) } }
    public var records: [Record] { state.withLock { $0.records } }

    /// The key presses and backspaces performed, in order.
    public var actions: [TypingAction] {
        records.compactMap { if case .action(let action, _) = $0 { action } else { nil } }
    }

    public func setHook(_ hook: Hook?) {
        state.withLock { $0.hook = hook }
    }

    /// Makes `perform` throw once `index` records have been made.
    public func fail(atRecord index: Int, with error: any Error) {
        state.withLock { $0.failure = (index, error) }
    }

    /// Makes `prepare` throw.
    public func failPrepare(with error: (any Error)?) {
        state.withLock { $0.prepareError = error }
    }

    public func prepare() async throws {
        if let error = state.withLock({ $0.prepareError }) { throw error }
    }

    public func perform(_ action: TypingAction, hold: Duration) async throws {
        let (index, hook, failure) = state.withLock { ($0.records.count, $0.hook, $0.failure) }
        if let failure, index >= failure.index { throw failure.error }
        await hook?(index, action)
        state.withLock { state in
            switch action {
            case .key(let character): state.buffer.append(character)
            case .backspace: if !state.buffer.isEmpty { state.buffer.removeLast() }
            case .wait: break
            }
            state.records.append(.action(action, hold: hold))
        }
        if let clock, hold > .zero {
            try? await clock.sleep(for: hold)
        }
    }

    public func insertImmediately(_ text: String) async throws {
        state.withLock { state in
            state.buffer.append(contentsOf: text)
            state.records.append(.immediate(text))
        }
    }
}
