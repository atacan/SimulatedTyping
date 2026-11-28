#if os(macOS)
import ApplicationServices
import Carbon.HIToolbox
import SimulatedTypingCore
import SimulatedTypingLayout

/// What to do about modifier keys the user is physically holding while text is typed.
///
/// With push-to-talk, a modifier such as right Option or right Command can still be down
/// when typing starts. Left alone, Option would turn letters into symbols and Command would
/// turn them into shortcuts.
public enum ModifierPolicy: Sendable, Equatable {
    /// Set the modifier flags explicitly on every synthetic event, so held keys are ignored.
    case override
    /// Wait until no modifier key is held before each key press.
    case waitForRelease
}

/// Types into whichever app has keyboard focus by posting key events.
///
/// Characters on the active keyboard layout are typed as real key presses, with Shift and
/// Option as needed and dead key sequences for accented letters. Characters the layout has
/// no key for, such as emoji, are injected as Unicode text on a key event.
///
/// - Important: Posting events requires the Accessibility permission (see
///   ``isTrusted(prompt:)``) and does not work from a sandboxed app.
///
/// Every event carries ``syntheticEventTag`` in its `eventSourceUserData` field, so your own
/// event taps can tell this output's events from real key presses.
public actor CGEventOutput: TypingOutput {
    /// The value written to `CGEventField.eventSourceUserData` on every event this output posts.
    public static let syntheticEventTag: Int64 = 0x4854_7970_696E  // "HTypin"

    public struct Configuration: Sendable {
        public var modifierPolicy: ModifierPolicy
        /// The smallest time between two key presses. Some apps may drop or reorder events
        /// that arrive too fast. TextEdit and an Electron app kept every key at 1 ms in
        /// manual tests; the default leaves a little room. Raise it if an app loses keys.
        public var minimumInterval: Duration
        /// The shortest time a key is held, whatever the plan asks for.
        public var minimumHold: Duration
        /// Whether Shift and Option get their own key down and key up events around a key,
        /// as on a real keyboard. When `false`, only the flags on the key event carry them.
        public var postsModifierKeyEvents: Bool
        /// How long ``ModifierPolicy/waitForRelease`` waits before giving up with
        /// ``TypingError/modifierKeysHeld``.
        public var modifierReleaseTimeout: Duration
        /// The most UTF-16 code units injected per event by ``CGEventOutput/insertImmediately(_:)``.
        public var immediateChunkSize: Int

        public init(
            modifierPolicy: ModifierPolicy = .override,
            minimumInterval: Duration = .milliseconds(2),
            minimumHold: Duration = .milliseconds(2),
            postsModifierKeyEvents: Bool = true,
            modifierReleaseTimeout: Duration = .seconds(10),
            immediateChunkSize: Int = 20
        ) {
            self.modifierPolicy = modifierPolicy
            self.minimumInterval = minimumInterval
            self.minimumHold = minimumHold
            self.postsModifierKeyEvents = postsModifierKeyEvents
            self.modifierReleaseTimeout = modifierReleaseTimeout
            self.immediateChunkSize = immediateChunkSize
        }
    }

    public nonisolated let minimumInterval: Duration
    private let configuration: Configuration
    private let layout: KeyboardLayoutProvider
    /// A private state table keeps physically held modifiers out of the events' implied state.
    private let source: CGEventSource?

    public init(layout: KeyboardLayoutProvider, configuration: Configuration = .init()) {
        self.layout = layout
        self.configuration = configuration
        self.minimumInterval = configuration.minimumInterval
        let source = CGEventSource(stateID: .privateState)
        source?.userData = Self.syntheticEventTag
        // Do not hold back the user's own keyboard and mouse after each synthetic event.
        source?.localEventsSuppressionInterval = 0
        self.source = source
    }

    // MARK: Permissions and state

    /// Whether this process may post key events to other apps.
    ///
    /// - Parameter prompt: If `true` and the process is not trusted, the system shows its
    ///   dialog pointing the user to Privacy & Security > Accessibility.
    public static func isTrusted(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    /// Whether secure event input is on, as it is in password fields and in terminals with
    /// secure keyboard entry. Synthetic key events are dropped while it is.
    public static var isSecureInputEnabled: Bool {
        IsSecureEventInputEnabled()
    }

    /// Whether the user is physically holding Command, Option, Control or Shift.
    ///
    /// This asks for the state of the modifier keys themselves rather than the current
    /// modifier flags: the flags are overwritten by this output's own events, which carry
    /// explicit flags, so they stop reflecting what the user is holding once typing starts.
    public static var areModifiersHeld: Bool {
        modifierKeyCodes.contains { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
    }

    private static let modifierKeyCodes = [
        kVK_Command, kVK_RightCommand, kVK_Option, kVK_RightOption,
        kVK_Control, kVK_RightControl, kVK_Shift, kVK_RightShift,
    ]

    // MARK: TypingOutput

    public func prepare() async throws {
        guard Self.isTrusted(prompt: false) else { throw TypingError.accessibilityNotTrusted }
        try await waitUntilReady()
    }

    public func perform(_ action: TypingAction, hold: Duration) async throws {
        try await waitUntilReady()
        let hold = max(hold, configuration.minimumHold)
        switch action {
        case .wait:
            break
        case .backspace:
            try await press([.backspace], hold: hold)
        case .key(let character):
            if let strokes = layout.layout?.strokes(for: character) {
                try await press(strokes, hold: hold)
            } else if character.isNewline {
                try await press([.returnKey], hold: hold)
            } else {
                try await pressUnicode(Array(String(character).utf16), hold: hold)
            }
        }
    }

    public func insertImmediately(_ text: String) async throws {
        try await waitUntilReady()
        var chunk: [UInt16] = []
        for character in text {
            // Line breaks and tabs go through their keys: many apps ignore them as injected text.
            if character.isNewline || character == "\t" {
                try await inject(chunk)
                chunk.removeAll(keepingCapacity: true)
                try await press([character == "\t" ? .tab : .returnKey], hold: configuration.minimumHold)
                try? await Task.sleep(for: configuration.minimumInterval)
                continue
            }
            let units = Array(String(character).utf16)
            if chunk.count + units.count > max(1, configuration.immediateChunkSize) {
                try await inject(chunk)
                chunk.removeAll(keepingCapacity: true)
            }
            chunk.append(contentsOf: units)
        }
        try await inject(chunk)
    }

    private func inject(_ units: [UInt16]) async throws {
        guard !units.isEmpty else { return }
        try await pressUnicode(units, hold: configuration.minimumHold)
        try? await Task.sleep(for: configuration.minimumInterval)
    }

    // MARK: Posting

    /// Fails if secure input is on, and under ``ModifierPolicy/waitForRelease`` waits for held modifiers.
    private func waitUntilReady() async throws {
        guard !Self.isSecureInputEnabled else { throw TypingError.secureInputEnabled }
        guard configuration.modifierPolicy == .waitForRelease else { return }
        let deadline = ContinuousClock.now + configuration.modifierReleaseTimeout
        while Self.areModifiersHeld {
            guard ContinuousClock.now < deadline else { throw TypingError.modifierKeysHeld }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    /// Presses the strokes in order. All but the last are tapped briefly (dead keys); the
    /// last is held for `hold`.
    private func press(_ strokes: [KeyStroke], hold: Duration) async throws {
        for (index, stroke) in strokes.enumerated() {
            let isLast = index == strokes.count - 1
            try keyDown(stroke)
            // A key that went down always comes back up, even if the task is cancelled meanwhile.
            try? await Task.sleep(for: isLast ? hold : configuration.minimumHold)
            try keyUp(stroke)
            if !isLast {
                try? await Task.sleep(for: configuration.minimumInterval)
            }
        }
    }

    private func keyDown(_ stroke: KeyStroke) throws {
        if configuration.postsModifierKeyEvents {
            var flags: CGEventFlags = []
            if stroke.modifiers.contains(.shift) {
                flags.insert(.maskShift)
                try post(keyCode: UInt16(kVK_Shift), keyDown: true, flags: flags)
            }
            if stroke.modifiers.contains(.option) {
                flags.insert(.maskAlternate)
                try post(keyCode: UInt16(kVK_Option), keyDown: true, flags: flags)
            }
        }
        try post(keyCode: stroke.keyCode, keyDown: true, flags: Self.flags(for: stroke.modifiers))
    }

    private func keyUp(_ stroke: KeyStroke) throws {
        var flags = Self.flags(for: stroke.modifiers)
        try post(keyCode: stroke.keyCode, keyDown: false, flags: flags)
        guard configuration.postsModifierKeyEvents else { return }
        if stroke.modifiers.contains(.option) {
            flags.remove(.maskAlternate)
            try post(keyCode: UInt16(kVK_Option), keyDown: false, flags: flags)
        }
        if stroke.modifiers.contains(.shift) {
            flags.remove(.maskShift)
            try post(keyCode: UInt16(kVK_Shift), keyDown: false, flags: flags)
        }
    }

    /// Types text that has no key by attaching it to a key event as a Unicode string.
    private func pressUnicode(_ units: [UInt16], hold: Duration) async throws {
        try post(keyCode: 0, keyDown: true, flags: [], unicode: units)
        try? await Task.sleep(for: hold)
        try post(keyCode: 0, keyDown: false, flags: [], unicode: units)
    }

    private func post(keyCode: UInt16, keyDown: Bool, flags: CGEventFlags, unicode: [UInt16]? = nil) throws {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) else {
            throw TypingError.eventCreationFailed
        }
        // Explicit flags on every event: a physically held Option or Command must not leak in.
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        if let unicode {
            event.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: unicode)
        }
        event.post(tap: .cghidEventTap)
    }

    private static func flags(for modifiers: KeyModifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        return flags
    }
}
#endif
