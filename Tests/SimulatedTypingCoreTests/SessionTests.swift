import SimulatedTypingCore
import SimulatedTypingTestSupport
import Synchronization
import Testing

private struct Rig {
    let clock = VirtualClock()
    let output: RecordingOutput
    let session: TypingSession

    init(_ configuration: TypingConfiguration = .init(seed: 1), minimumInterval: Duration = .zero) {
        output = RecordingOutput(minimumInterval: minimumInterval, clock: clock)
        session = TypingSession(output: output, configuration: configuration, clock: clock)
    }
}

private let typoHeavy = TypingConfiguration(speed: .realistic, accuracy: 0.7, seed: 5)
private let sentence = "Because their friend received the separate letters until tomorrow."

@Suite struct SessionTests {
    @Test func typesTextAllAtOnce() async throws {
        let rig = Rig(.init(speed: .realistic, seed: 1))
        try await rig.session.type(pangram)
        #expect(rig.output.text == pangram)
        #expect(await rig.session.typedText == pangram)
        // No real sleeping: the virtual clock carried the whole plan.
        #expect(rig.clock.elapsed > .seconds(5))
    }

    @Test func typeAppendsToEarlierText() async throws {
        let rig = Rig()
        try await rig.session.type("Hello")
        try await rig.session.type(", world")
        #expect(rig.output.text == "Hello, world")
    }

    @Test func sessionFollowsThePlannerExactly() async throws {
        let configuration = TypingConfiguration(speed: .realistic, accuracy: 0.8, seed: 11)
        let rig = Rig(configuration)
        try await rig.session.type(paragraph)

        var generator = SeededGenerator(seed: 11)
        let plan = TypingPlanner(configuration: configuration).plan(paragraph, using: &generator)
        let planned = plan.steps.map(\.action).filter { if case .wait = $0 { false } else { true } }
        #expect(rig.output.actions == planned)
        #expect(rig.clock.elapsed == plan.duration)
    }

    @Test func typosAreCorrected() async throws {
        let rig = Rig(typoHeavy)
        try await rig.session.type(sentence)
        #expect(rig.output.text == sentence)
        #expect(rig.output.actions.contains(.backspace))
    }

    @Test func emitsEvents() async throws {
        let rig = Rig()
        try await rig.session.type("Hi")
        var seen: [String] = []
        for await event in rig.session.events {
            switch event {
            case .started: seen.append("started")
            case .typed(let character): seen.append(String(character))
            case .finished: seen.append("finished")
            default: seen.append("other")
            }
            if case .finished = event { break }
        }
        #expect(seen == ["started", "H", "i", "finished"])
    }

    // MARK: Cancel

    @Test func cancelStopsAndLeavesTextAsTyped() async throws {
        let rig = Rig()
        rig.output.setHook { [session = rig.session] index, _ in
            if index == 10 { await session.cancel() }
        }
        await #expect(throws: CancellationError.self) {
            try await rig.session.type(pangram)
        }
        // The key in flight when cancel arrived still lands.
        #expect(rig.output.text == String(pangram.prefix(11)))
        #expect(await rig.session.targetText == rig.output.text)
    }

    @Test func cancelAtAnyStepNeverLeavesATypo() async throws {
        let stepCount = try await {
            let rig = Rig(typoHeavy)
            try await rig.session.type(sentence)
            return rig.output.records.count
        }()
        #expect(stepCount > sentence.count)

        for cancelIndex in 0..<stepCount {
            let rig = Rig(typoHeavy)
            rig.output.setHook { [session = rig.session] index, _ in
                if index == cancelIndex { await session.cancel() }
            }
            try? await rig.session.type(sentence)
            #expect(sentence.hasPrefix(rig.output.text), "cancel at \(cancelIndex) left \(rig.output.text)")
        }
    }

    @Test func taskCancellationActsAsCancel() async throws {
        let rig = Rig()
        let gate = Mutex<Task<Void, Error>?>(nil)
        rig.output.setHook { index, _ in
            if index == 5 { gate.withLock { $0?.cancel() } }
        }
        let task = Task { try await rig.session.type(pangram) }
        gate.withLock { $0 = task }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(pangram.hasPrefix(rig.output.text))
        #expect(rig.output.text.count < pangram.count)
    }

    // MARK: Flush

    @Test func flushInsertsTheRestImmediately() async throws {
        let rig = Rig()
        rig.output.setHook { [session = rig.session] index, _ in
            if index == 4 { Task { try? await session.flush() } }
        }
        try await rig.session.type(pangram)
        #expect(rig.output.text == pangram)
        #expect(rig.output.records.contains { if case .immediate = $0 { true } else { false } })
        #expect(rig.output.records.count < pangram.count)
    }

    @Test func flushAtAnyStepUndoesPendingTyposFirst() async throws {
        let stepCount = try await {
            let rig = Rig(typoHeavy)
            try await rig.session.type(sentence)
            return rig.output.records.count
        }()
        for flushIndex in 0..<stepCount {
            let rig = Rig(typoHeavy)
            rig.output.setHook { [session = rig.session] index, _ in
                if index == flushIndex { Task { try? await session.flush() } }
            }
            try await rig.session.type(sentence)
            #expect(rig.output.text == sentence, "flush at \(flushIndex)")
        }
    }

    // MARK: Pause

    @Test func pauseHoldsUntilResume() async throws {
        let rig = Rig()
        rig.output.setHook { [session = rig.session] index, _ in
            if index == 3 { await session.pause() }
        }
        let task = Task { try await rig.session.type(pangram) }
        for await event in rig.session.events {
            if case .paused = event { break }
        }
        // Give the run loop every chance to type more; it must not.
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.output.text == String(pangram.prefix(4)))
        #expect(await rig.session.isPaused)

        await rig.session.resume()
        try await task.value
        #expect(rig.output.text == pangram)
    }

    @Test func cancelWhilePausedStops() async throws {
        let rig = Rig()
        rig.output.setHook { [session = rig.session] index, _ in
            if index == 3 { await session.pause() }
        }
        let task = Task { try await rig.session.type(pangram) }
        for await event in rig.session.events {
            if case .paused = event { break }
        }
        await rig.session.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(rig.output.text == String(pangram.prefix(4)))
    }

    // MARK: Time cap and minimum interval

    @Test func timeCapOverflowIsInsertedImmediately() async throws {
        let configuration = TypingConfiguration(speed: .realistic, maxDuration: .milliseconds(200), seed: 1)
        let rig = Rig(configuration, minimumInterval: .milliseconds(10))
        try await rig.session.type(paragraph)
        #expect(rig.output.text == paragraph)
        #expect(rig.clock.elapsed <= .milliseconds(200))
        #expect(rig.output.records.contains { if case .immediate = $0 { true } else { false } })
    }

    // MARK: Failures

    @Test func outputErrorsSurfaceAndStopTyping() async throws {
        let rig = Rig()
        rig.output.fail(atRecord: 6, with: TypingError.secureInputEnabled)
        await #expect(throws: TypingError.secureInputEnabled) {
            try await rig.session.type(pangram)
        }
        #expect(rig.output.text == String(pangram.prefix(6)))
        #expect(await !rig.session.isTyping)
    }

    @Test func prepareErrorsPreventTyping() async throws {
        let rig = Rig()
        rig.output.failPrepare(with: TypingError.accessibilityNotTrusted)
        await #expect(throws: TypingError.accessibilityNotTrusted) {
            try await rig.session.type(pangram)
        }
        #expect(rig.output.text.isEmpty)

        // The session recovers once the output works again.
        rig.output.failPrepare(with: nil)
        try await rig.session.type("ok")
        #expect(rig.output.text == "ok")
    }
}

@Suite struct StreamingTests {
    static let script = [
        "I",
        "I scream",
        "Ice cream",
        "Ice cream is",
        "Ice cream is grey",
        "Ice cream is great",
        "Ice cream is great, and so is cake.",
    ]

    @Test func followsRevisedTargets() async throws {
        let rig = Rig(.init(speed: .realistic, seed: 2))
        for partial in Self.script {
            await rig.session.setTarget(partial)
            try await rig.session.finish()
            #expect(rig.output.text == partial)
        }
    }

    @Test(arguments: [1.0, 0.75])
    func convergesWhenTargetsArriveMidTyping(accuracy: Double) async throws {
        // Deliver each next partial after a few more keystrokes, whatever the session is doing.
        for spacing in 1...9 {
            let rig = Rig(.init(speed: .realistic, accuracy: accuracy, seed: UInt64(spacing)))
            let next = Mutex(1)
            rig.output.setHook { [session = rig.session] index, _ in
                let partial: String? = next.withLock { position in
                    guard index >= position * spacing, position < Self.script.count else { return nil }
                    defer { position += 1 }
                    return Self.script[position]
                }
                if let partial { await session.setTarget(partial) }
            }
            await rig.session.setTarget(Self.script[0])
            try await rig.session.finish()
            // Anything not yet delivered goes in now.
            rig.output.setHook(nil)
            await rig.session.setTarget(Self.script.last!)
            try await rig.session.finish()
            #expect(rig.output.text == Self.script.last!, "spacing \(spacing)")
        }
    }

    @Test func randomRevisionsConverge() async throws {
        var generator = SeededGenerator(seed: 4)
        let rig = Rig(.init(speed: .fast, accuracy: 0.85, seed: 4))
        var target = ""
        for _ in 0..<60 {
            let keep = Int.random(in: max(0, target.count - 20)...target.count, using: &generator)
            let words = ["the ", "weird ", "friend ", "é ", "👍 ", "received, ", "No. "]
            target = String(target.prefix(keep)) + (0..<3).map { _ in words.randomElement(using: &generator)! }.joined()
            await rig.session.setTarget(target)
            if Bool.random(using: &generator) { try await rig.session.finish() }
        }
        try await rig.session.finish()
        #expect(rig.output.text == target)
    }

    @Test func oversizedRevisionIsRejected() async throws {
        let rig = Rig(.init(seed: 1, maxBackspaces: 5))
        try await rig.session.type("The quick brown fox")
        await rig.session.setTarget("A slow red fox")
        await #expect(throws: TypingError.backspaceLimitExceeded(required: 19, limit: 5)) {
            try await rig.session.finish()
        }
        #expect(rig.output.text == "The quick brown fox")

        // A later, reachable target is still honoured.
        await rig.session.setTarget("The quick brown cat")
        try await rig.session.finish()
        #expect(rig.output.text == "The quick brown cat")
    }

    @Test func resetStartsAFreshText() async throws {
        let rig = Rig()
        try await rig.session.type("one")
        await rig.session.reset()
        await rig.session.setTarget("two")
        try await rig.session.finish()
        #expect(rig.output.text == "onetwo")
    }
}
