/// Something that happened during a typing session.
public enum TypingEvent: Sendable {
    /// Typing began or picked up again after being idle.
    case started
    /// A key went down for this character.
    case typed(Character)
    /// A backspace went down.
    case deleted
    /// Text was inserted in one go, by a flush or because a time cap ran out.
    case insertedImmediately(String)
    case paused
    case resumed
    /// A streamed revision needed more backspaces than allowed and was not carried out.
    case revisionRejected(required: Int, limit: Int)
    /// The output now matches the target text.
    case finished
    /// Typing stopped early at the caller's request. The text on screen has no pending typo.
    case cancelled
    /// Typing stopped because the output failed.
    case failed(any Error)
}

/// Types text into an output the way a person would.
///
/// A session keeps track of the text it has typed. ``type(_:)`` adds to that text;
/// ``setTarget(_:)`` replaces the wanted text as a whole, and the session backspaces and
/// retypes as needed to get there. Use one session per piece of text: create a new one, or
/// call ``reset()``, when the caret moves somewhere else.
///
/// ```swift
/// let session = TypingSession(output: output)
/// try await session.type("Hello, world.")
///
/// // Streaming: partial transcripts that may be revised.
/// await session.setTarget("I scream")
/// await session.setTarget("Ice cream is")
/// await session.setTarget("Ice cream is great.")
/// try await session.finish()
/// ```
public actor TypingSession {
    /// Events from this session, in order. Supports a single consumer. If nobody is
    /// reading, only the most recent few thousand events are kept.
    public nonisolated let events: AsyncStream<TypingEvent>
    private let eventContinuation: AsyncStream<TypingEvent>.Continuation

    private let output: any TypingOutput
    private let sound: (any KeySoundPlayer)?
    private let clock: any Clock<Duration>
    private let planner: TypingPlanner
    private var generator: SeededGenerator

    /// What is on screen, as far as the session knows.
    private var reconciler: StreamReconciler
    /// What should be on screen.
    private var target: [Character] = []
    private var targetRevision = 0

    private var runner: Task<Void, Never>?
    private var failure: (any Error)?
    private var paused = false
    private var cancelRequested = false
    private var flushRequested = false

    // At most one of these is set: the run loop is either sleeping or parked while paused.
    private var sleeper: Task<Void, Never>?
    private var parked: CheckedContinuation<Void, Never>?

    /// - Parameters:
    ///   - output: Where the keystrokes go.
    ///   - configuration: Speed, accuracy, time cap and seed.
    ///   - geometry: The physical keyboard, used to judge awkward key transitions and likely
    ///     typos. Pass the layout module's geometry when typing through the active input source.
    ///   - sound: Plays a sound at each key down. `nil` for silence.
    ///   - clock: The clock used for delays between keys.
    public init(
        output: any TypingOutput,
        configuration: TypingConfiguration = .init(),
        geometry: any KeyGeometry = .ansiQWERTY,
        sound: (any KeySoundPlayer)? = nil,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.output = output
        self.sound = sound
        self.clock = clock
        self.planner = TypingPlanner(configuration: configuration, geometry: geometry)
        self.generator = configuration.seed.map(SeededGenerator.init(seed:)) ?? .randomlySeeded()
        self.reconciler = StreamReconciler(maxBackspaces: configuration.maxBackspaces)
        // Bounded, so a session nobody listens to does not pile up events forever.
        (events, eventContinuation) = AsyncStream.makeStream(
            of: TypingEvent.self, bufferingPolicy: .bufferingNewest(4096)
        )
    }

    deinit {
        eventContinuation.finish()
    }

    // MARK: State

    /// The text the session has put on screen so far.
    public var typedText: String { reconciler.text }
    /// The text the session is working towards.
    public var targetText: String { String(target) }
    public var isTyping: Bool { runner != nil }
    public var isPaused: Bool { paused }

    // MARK: All at once

    /// Types `text` after whatever this session has typed before, and returns when it is done.
    ///
    /// - Throws: `CancellationError` if cancelled, or the output's error if it fails.
    public func type(_ text: String) async throws {
        setTarget(String(target) + text)
        try await finish()
    }

    // MARK: Streaming

    /// Replaces the full text the session should arrive at.
    ///
    /// The session finds the smallest edit at the tail: it backspaces to the longest common
    /// prefix with what it has typed, then types the rest. A new target that arrives in the
    /// middle of a typo correction takes effect once the correction is complete.
    ///
    /// A revision that needs more than ``TypingConfiguration/maxBackspaces`` backspaces is
    /// not carried out: the session emits ``TypingEvent/revisionRejected(required:limit:)``,
    /// keeps the text as it is, and ``finish()`` throws unless a later target is reachable.
    public func setTarget(_ text: String) {
        target = Array(text)
        targetRevision &+= 1
        if runner == nil { failure = nil }
        startRunnerIfNeeded()
    }

    /// Returns when the output matches the target.
    ///
    /// - Throws: `CancellationError` if cancelled, or the error that stopped typing.
    public func finish() async throws {
        try await withTaskCancellationHandler {
            while let runner {
                await runner.value
            }
            if let failure {
                self.failure = nil
                throw failure
            }
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    // MARK: Control

    /// Stops typing after the current key. Takes effect between steps, never between a key
    /// down and its key up.
    public func pause() {
        guard !paused else { return }
        paused = true
        eventContinuation.yield(.paused)
    }

    public func resume() {
        guard paused else { return }
        paused = false
        eventContinuation.yield(.resumed)
        wake()
    }

    /// Stops typing and leaves the text as typed so far. If a typo is on screen, it is
    /// removed first, so cancelling never leaves a mistake behind.
    public func cancel() {
        guard runner != nil else { return }
        cancelRequested = true
        wake()
    }

    /// Inserts everything that remains in one go, after removing any pending typo.
    public func flush() async throws {
        if runner != nil {
            flushRequested = true
            wake()
        }
        try await finish()
    }

    /// Stops typing and forgets the typed text, so the next text starts fresh.
    /// Nothing is deleted from the screen.
    public func reset() async {
        cancel()
        while let runner {
            await runner.value
        }
        failure = nil
        target = []
        reconciler.reset()
    }

    // MARK: Run loop

    private func startRunnerIfNeeded() {
        guard runner == nil, reconciler.committed != target else { return }
        failure = nil
        runner = Task { await self.run() }
    }

    private func run() async {
        eventContinuation.yield(.started)
        do {
            sound?.prepare()
            try await output.prepare()
            try await typeUntilCaughtUp()
            eventContinuation.yield(.finished)
        } catch {
            // From here on the wanted text is whatever made it to the screen.
            target = reconciler.committed
            failure = error
            eventContinuation.yield(error is CancellationError ? .cancelled : .failed(error))
        }
        cancelRequested = false
        flushRequested = false
        runner = nil
    }

    private func typeUntilCaughtUp() async throws {
        while reconciler.committed != target {
            let planTarget = target
            let revision = targetRevision
            let edit: TailEdit
            do {
                edit = try reconciler.edit(to: planTarget)
            } catch {
                if case .backspaceLimitExceeded(let required, let limit) = error {
                    eventContinuation.yield(.revisionRejected(required: required, limit: limit))
                }
                throw error
            }
            let insertionPoint = reconciler.committed.count - edit.deleteCount
            let plan = planner.plan(
                edit: edit,
                precedingCharacter: insertionPoint > 0 ? reconciler.committed[insertionPoint - 1] : nil,
                minimumInterval: output.minimumInterval,
                context: String(planTarget),
                using: &generator
            )

            var completed = true
            for step in plan.steps {
                guard try await waitForTurn(step.delayBefore, planTarget: planTarget, revision: revision) else {
                    completed = false
                    break
                }
                try await carryOut(step)
            }
            // A cancel or flush that arrived during the last step still counts.
            if completed, try await waitForTurn(.zero, planTarget: planTarget, revision: revision),
               !plan.immediateTail.isEmpty {
                try await insertImmediately(plan.immediateTail)
            }
        }
    }

    /// Waits out the delay before a step while honouring pause, cancel, flush and new targets.
    ///
    /// - Returns: `false` if the current plan should be abandoned and a new one made.
    private func waitForTurn(_ delay: Duration, planTarget: [Character], revision: Int) async throws -> Bool {
        var remaining: Duration? = delay
        while true {
            if cancelRequested {
                try await removePendingTypo(planTarget: planTarget)
                throw CancellationError()
            }
            if flushRequested {
                flushRequested = false
                try await flushNow()
                return false
            }
            if paused {
                await withCheckedContinuation { parked = $0 }
                continue
            }
            // Never abandon a plan in the middle of a typo: finish the correction first.
            if targetRevision != revision, reconciler.isPrefix(of: planTarget) {
                return false
            }
            guard let delay = remaining else { return true }
            remaining = nil
            await sleep(for: delay)
        }
    }

    private func carryOut(_ step: PlannedStep) async throws {
        switch step.action {
        case .wait(let pause):
            await sleep(for: pause)
        case .key(let character):
            sound?.play(KeySoundKind(for: character))
            try await output.perform(step.action, hold: step.holdDuration)
            reconciler.apply(step.action)
            eventContinuation.yield(.typed(character))
        case .backspace:
            sound?.play(.backspace)
            try await output.perform(.backspace, hold: step.holdDuration)
            reconciler.apply(.backspace)
            eventContinuation.yield(.deleted)
        }
    }

    /// Backspaces, as fast as the output allows, until the screen shows a correct beginning of the plan's target.
    private func removePendingTypo(planTarget: [Character]) async throws {
        let excess = reconciler.committed.count - reconciler.commonPrefixCount(with: planTarget)
        try await backspaceImmediately(excess)
    }

    private func flushNow() async throws {
        let edit = try reconciler.edit(to: target)
        try await backspaceImmediately(edit.deleteCount)
        if !edit.insertion.isEmpty {
            try await insertImmediately(edit.insertion)
        }
    }

    private func backspaceImmediately(_ count: Int) async throws {
        guard count > 0 else { return }
        for _ in 0..<count {
            try await output.perform(.backspace, hold: .zero)
            reconciler.apply(.backspace)
            eventContinuation.yield(.deleted)
            if output.minimumInterval > .zero {
                try? await clock.sleep(for: output.minimumInterval)
            }
        }
    }

    private func insertImmediately(_ text: String) async throws {
        try await output.insertImmediately(text)
        reconciler.commit(insertion: text)
        eventContinuation.yield(.insertedImmediately(text))
    }

    /// Sleeps on the session's clock. Control methods can cut the sleep short with ``wake()``.
    private func sleep(for duration: Duration) async {
        guard duration > .zero else { return }
        let clock = self.clock
        let task = Task { _ = try? await clock.sleep(for: duration) }
        sleeper = task
        await task.value
        sleeper = nil
    }

    private func wake() {
        sleeper?.cancel()
        parked?.resume()
        parked = nil
    }
}
