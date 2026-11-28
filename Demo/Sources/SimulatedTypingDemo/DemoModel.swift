import AppKit
import SimulatedTyping
import Observation

enum Destination: String, CaseIterable, Identifiable {
    case frontmostApp = "Frontmost app"
    case thisWindow = "This window"
    var id: Self { self }
}

enum SpeedChoice: String, CaseIterable, Identifiable {
    case fast = "Fast"
    case realistic = "Realistic"
    case custom = "Custom"
    var id: Self { self }
}

@MainActor
@Observable
final class DemoModel {
    // What to type
    var scenario = Scenario.all[0] { didSet { apply(scenario) } }
    var text = Scenario.all[0].text
    var destination = Destination.frontmostApp

    // How to type it
    var speedChoice = SpeedChoice.fast
    var customWPM = 120.0
    var customVariability = 0.25
    var accuracy = 1.0
    var useSeed = false
    var seed = 1
    var useTimeCap = false
    var timeCapSeconds = 5.0
    var modifierPolicy = ModifierPolicy.override
    var rateTestMilliseconds = 8.0

    // Sound
    var soundEnabled = true
    var preset = KeySoundPreset.softLaptop { didSet { sound.preset = preset } }
    var volume = 0.6 { didSet { sound.volume = Float(volume) } }
    var isMuted = false { didSet { sound.isMuted = isMuted } }

    // Status
    private(set) var status = "Ready."
    private(set) var isRunning = false
    private(set) var isPaused = false
    private(set) var keyCount = 0
    private(set) var backspaceCount = 0
    private(set) var isTrusted = CGEventOutput.isTrusted(prompt: false)
    /// Result of the last comparison between what was typed and what was expected.
    private(set) var verdict = ""
    /// What the last run should have left on screen. `nil` if it cannot be checked.
    @ObservationIgnored private var expected: String?

    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored private let sound = SynthesizedKeySoundPlayer()
    @ObservationIgnored private var session: TypingSession?
    @ObservationIgnored private var work: Task<Void, Never>?

    var configuration: TypingConfiguration {
        let speed: SpeedProfile = switch speedChoice {
        case .fast: .fast
        case .realistic: .realistic
        case .custom: .custom(wpm: customWPM, variability: customVariability)
        }
        return TypingConfiguration(
            speed: speed,
            accuracy: accuracy,
            maxDuration: useTimeCap ? .seconds(timeCapSeconds) : nil,
            seed: useSeed ? UInt64(max(0, seed)) : nil
        )
    }

    // MARK: Actions

    /// Runs the selected scenario with the current settings.
    func runScenario() {
        switch scenario.action {
        case .type: typeAllAtOnce()
        case .stream: replayStream()
        case .rate: rateTest()
        }
    }

    /// Compares the clipboard with what the last run should have typed. Select all and copy
    /// in the target app first.
    func checkClipboard() {
        guard let expected else {
            verdict = "Nothing to check yet: run a scenario first."
            return
        }
        verdict = Self.compare(NSPasteboard.general.string(forType: .string) ?? "", with: expected)
    }

    private func apply(_ scenario: Scenario) {
        text = scenario.text
        speedChoice = scenario.speed
        accuracy = scenario.accuracy
        useTimeCap = scenario.timeCap != nil
        if let cap = scenario.timeCap { timeCapSeconds = cap }
        verdict = ""
    }

    func typeAllAtOnce() {
        let text = text
        expected = scenario.verifies ? text : nil
        run { session in
            try await session.type(text)
        }
    }

    /// Replays partial transcripts with revisions, the way a streaming recogniser delivers them.
    func replayStream() {
        expected = Scenario.streamScript.last
        run { session in
            for partial in Scenario.streamScript {
                await session.setTarget(partial)
                try await Task.sleep(for: .milliseconds(450))
            }
            try await session.finish()
        }
    }

    /// Types a checkable pattern at a fixed interval, bypassing the planner, to find the
    /// smallest interval an app handles without dropping or reordering keys.
    func rateTest() {
        guard ensureTrusted(), work == nil else { return }
        let interval = Duration.milliseconds(rateTestMilliseconds)
        let policy = modifierPolicy
        expected = Scenario.ratePattern
        begin {
            try await self.countdown()
            let output = CGEventOutput(
                layout: KeyboardLayoutProvider(),
                configuration: .init(modifierPolicy: policy, minimumInterval: .zero, minimumHold: .zero)
            )
            try await output.prepare()
            let started = ContinuousClock.now
            for character in Scenario.ratePattern {
                try await output.perform(.key(character), hold: interval / 2)
                try await Task.sleep(for: interval / 2)
            }
            let elapsed = ContinuousClock.now - started
            let actual = elapsed / Scenario.ratePattern.count
            self.status = "Rate test done: asked for \(interval.formatted(.units(allowed: [.milliseconds]))) per key, "
                + "got \(actual.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))). "
                + "Compare the output with the pattern."
        }
    }

    func togglePause() {
        guard let session else { return }
        Task {
            if await session.isPaused { await session.resume() } else { await session.pause() }
        }
    }

    func cancel() {
        work?.cancel()
    }

    func flush() {
        guard let session else { return }
        Task { try? await session.flush() }
    }

    func requestTrust() {
        isTrusted = CGEventOutput.isTrusted(prompt: true)
    }

    func refreshTrust() {
        isTrusted = CGEventOutput.isTrusted(prompt: false)
    }

    func clearTextView() {
        textView?.string = ""
    }

    // MARK: Running

    private func run(_ body: @escaping @MainActor (TypingSession) async throws -> Void) {
        guard work == nil, let session = makeSession() else { return }
        self.session = session
        let needsCountdown = destination == .frontmostApp
        // The in-app target starts empty each run, so the result can be checked automatically.
        if destination == .thisWindow { textView?.string = "" }
        let events = Task { [weak self] in
            for await event in session.events { self?.handle(event) }
        }
        begin {
            defer {
                events.cancel()
                self.session = nil
            }
            if needsCountdown { try await self.countdown() }
            let started = ContinuousClock.now
            try await body(session)
            let elapsed = ContinuousClock.now - started
            let typed = await session.typedText
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
            let wpm = Double(typed.count) / 5 / (seconds / 60)
            self.status = "Done: \(typed.count) characters in "
                + "\(elapsed.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))) "
                + "(\(Int(wpm)) WPM), \(self.backspaceCount) backspaces."
            if self.destination == .thisWindow, let expected = self.expected, let textView = self.textView {
                self.verdict = Self.compare(textView.string, with: expected)
            } else if self.expected != nil {
                self.verdict = "To check: select all and copy in the target app, then press Check clipboard."
            }
        }
    }

    private func begin(_ body: @escaping @MainActor () async throws -> Void) {
        isRunning = true
        isPaused = false
        keyCount = 0
        backspaceCount = 0
        verdict = ""
        work = Task {
            do {
                try await body()
            } catch is CancellationError {
                status = "Cancelled."
            } catch let error as TypingError {
                status = "Failed: \(Self.describe(error))"
            } catch {
                status = "Failed: \(error)"
            }
            isRunning = false
            isPaused = false
            work = nil
        }
    }

    private func makeSession() -> TypingSession? {
        let player: (any KeySoundPlayer)? = soundEnabled ? sound : nil
        switch destination {
        case .frontmostApp:
            guard ensureTrusted() else { return nil }
            return .systemWide(
                configuration: configuration,
                output: .init(modifierPolicy: modifierPolicy),
                sound: player
            )
        case .thisWindow:
            guard let textView else { return nil }
            return .inApp(client: textView, configuration: configuration, sound: player)
        }
    }

    private func ensureTrusted() -> Bool {
        isTrusted = CGEventOutput.isTrusted(prompt: true)
        if !isTrusted {
            status = "Grant Accessibility access in System Settings > Privacy & Security, then try again."
        }
        return isTrusted
    }

    private func countdown() async throws {
        for remaining in stride(from: 3, to: 0, by: -1) {
            status = "Click into the target app… typing in \(remaining)"
            try await Task.sleep(for: .seconds(1))
        }
        status = "Typing…"
    }

    private func handle(_ event: TypingEvent) {
        switch event {
        case .started: if work != nil, !status.hasPrefix("Click") { status = "Typing…" }
        case .typed: keyCount += 1
        case .deleted: backspaceCount += 1
        case .paused:
            isPaused = true
            status = "Paused."
        case .resumed:
            isPaused = false
            status = "Typing…"
        case .insertedImmediately(let text): status = "Inserted \(text.count) characters in one go."
        case .revisionRejected(let required, let limit):
            status = "Revision needs \(required) backspaces; the limit is \(limit)."
        case .finished, .cancelled, .failed: break
        }
    }

    private static func describe(_ error: TypingError) -> String {
        switch error {
        case .accessibilityNotTrusted: "this app is not trusted for Accessibility."
        case .secureInputEnabled: "secure input is on (a password field or secure keyboard entry)."
        case .modifierKeysHeld: "a modifier key stayed held."
        case .backspaceLimitExceeded(let required, let limit):
            "a revision needed \(required) backspaces; the limit is \(limit)."
        case .outputUnavailable: "the text view is gone."
        case .eventCreationFailed: "the system refused to create a key event."
        }
    }

    // MARK: Checking

    /// Says whether `actual` is exactly `expected`, and if not, where they part ways.
    static func compare(_ actual: String, with expected: String) -> String {
        // Many apps add a final line break when copying; that is not a typing error.
        var actual = Array(actual)
        let expected = Array(expected)
        if actual.count == expected.count + 1, actual.last?.isNewline == true { actual.removeLast() }
        if actual == expected {
            return "✓ Exact match (\(expected.count) characters)."
        }
        let index = zip(actual, expected).prefix { $0 == $1 }.count
        func excerpt(_ characters: [Character]) -> String {
            let slice = characters[min(index, characters.count)...].prefix(24)
            return slice.isEmpty ? "(end of text)" : String(slice).replacingOccurrences(of: "\n", with: "⏎")
        }
        return "✗ Differs at character \(index + 1) of \(expected.count) (got \(actual.count)). "
            + "Expected “\(excerpt(expected))”, got “\(excerpt(actual))”."
    }
}
