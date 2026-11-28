/// One thing a typist does.
public enum TypingAction: Sendable, Equatable {
    /// Press and release the key or keys that produce this character.
    case key(Character)
    case backspace
    /// An extra pause that is not attached to a key, such as a moment of thought.
    case wait(Duration)
}

/// A ``TypingAction`` with its timing.
public struct PlannedStep: Sendable, Equatable {
    public var action: TypingAction
    /// Idle time between the end of the previous step and the start of this one.
    public var delayBefore: Duration
    /// Time between key down and key up. Zero for ``TypingAction/wait(_:)``.
    public var holdDuration: Duration

    public init(action: TypingAction, delayBefore: Duration = .zero, holdDuration: Duration = .zero) {
        self.action = action
        self.delayBefore = delayBefore
        self.holdDuration = holdDuration
    }

    /// Total time this step takes, including the delay before it.
    public var duration: Duration {
        if case .wait(let pause) = action { return delayBefore + pause }
        return delayBefore + holdDuration
    }
}

/// An ordered list of timed actions that turns the text on screen into the target text.
public struct TypingPlan: Sendable, Equatable {
    public var steps: [PlannedStep]
    /// Text to insert in one go after the last step. Non-empty only when a time cap could not
    /// be met by typing alone.
    public var immediateTail: String

    public init(steps: [PlannedStep] = [], immediateTail: String = "") {
        self.steps = steps
        self.immediateTail = immediateTail
    }

    /// Time from the start of the first step to the end of the last.
    public var duration: Duration {
        steps.reduce(.zero) { $0 + $1.duration }
    }

    /// The text that results from carrying out this plan on a buffer containing `initial`.
    public func replay(onto initial: String = "") -> String {
        var buffer = Array(initial)
        for step in steps {
            switch step.action {
            case .key(let character): buffer.append(character)
            case .backspace: if !buffer.isEmpty { buffer.removeLast() }
            case .wait: break
            }
        }
        return String(buffer) + immediateTail
    }
}
