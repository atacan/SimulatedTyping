/// A destination for typed text.
///
/// The package ships a system-wide output built on key events and an in-app output for
/// `NSTextInputClient`. Conform your own type to send keystrokes anywhere else.
public protocol TypingOutput: Sendable {
    /// The smallest time between two key presses this output handles reliably. The session
    /// never types faster than this, even when a time cap asks for more speed.
    var minimumInterval: Duration { get }

    /// Called once before a run of typing. Throw if the output cannot type right now, for
    /// example because a permission is missing.
    func prepare() async throws

    /// Carries out a key press or backspace, keeping the key down for `hold`.
    /// Returns after the key is released. Never called with ``TypingAction/wait(_:)``.
    func perform(_ action: TypingAction, hold: Duration) async throws

    /// Inserts text in one go. Used by flush and when a time cap cannot be met by typing.
    func insertImmediately(_ text: String) async throws
}

extension TypingOutput {
    public func prepare() async throws {}
}

/// The kinds of key that sound different.
public enum KeySoundKind: Sendable, Hashable, CaseIterable {
    case letter, space, returnKey, backspace, modifier

    /// The sound for the key that types `character`.
    public init(for character: Character) {
        if character.isNewline {
            self = .returnKey
        } else if character == " " {
            self = .space
        } else {
            self = .letter
        }
    }
}

/// Plays key press sounds.
///
/// - Note: When the microphone is live, key sounds from the speakers can disturb speech
///   recognition. The host app decides when to set ``isMuted``.
public protocol KeySoundPlayer: AnyObject, Sendable {
    /// Called when typing is about to start, so the first key sound is not late.
    /// Must return quickly. The default does nothing.
    func prepare()
    /// Plays the sound for one key press. Must return quickly; it is called at key-down time.
    func play(_ kind: KeySoundKind)
    var isMuted: Bool { get set }
    /// Linear gain in `0...1`.
    var volume: Float { get set }
}

extension KeySoundPlayer {
    public func prepare() {}
}

/// Reasons typing can fail.
public enum TypingError: Error, Sendable, Equatable {
    /// The process is not trusted for Accessibility, which system-wide key events require.
    case accessibilityNotTrusted
    /// Secure event input is on (a password field or a terminal's secure keyboard entry),
    /// so synthetic key events would be dropped.
    case secureInputEnabled
    /// A modifier key stayed physically held for longer than the output was willing to wait.
    case modifierKeysHeld
    /// A streamed revision reached further back than ``TypingConfiguration/maxBackspaces``.
    case backspaceLimitExceeded(required: Int, limit: Int)
    /// The text view an in-app output was typing into no longer exists.
    case outputUnavailable
    /// The system refused to create a key event.
    case eventCreationFailed
}
