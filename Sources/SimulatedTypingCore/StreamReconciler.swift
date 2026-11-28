/// An edit at the end of a text: delete some characters, then type new ones.
public struct TailEdit: Sendable, Equatable {
    /// Number of characters (grapheme clusters) to backspace.
    public var deleteCount: Int
    /// Text to type after the deletions.
    public var insertion: String

    public init(deleteCount: Int = 0, insertion: String = "") {
        self.deleteCount = deleteCount
        self.insertion = insertion
    }

    public var isEmpty: Bool { deleteCount == 0 && insertion.isEmpty }
}

/// Tracks the text committed to an output and works out how to turn it into a new target.
///
/// The edit is always the smallest one at the tail: backspace to the longest common prefix,
/// then type the rest. Comparison is by `Character` (grapheme cluster), so an emoji or an
/// accented letter counts as one backspace.
///
/// - Important: The reconciler assumes the caret sits at the end of the text it typed. It
///   cannot know that the user moved the caret or that the target app changed the text
///   (autocorrect, smart quotes, bracket pairing). In those cases revisions will delete the
///   wrong characters; the host should pause, cancel or flush when it sees real user input.
public struct StreamReconciler: Sendable, Equatable {
    /// The characters believed to be on screen.
    public private(set) var committed: [Character]
    /// The largest number of backspaces a single revision may need.
    public var maxBackspaces: Int

    public init(committed: String = "", maxBackspaces: Int = 80) {
        self.committed = Array(committed)
        self.maxBackspaces = maxBackspaces
    }

    public var text: String { String(committed) }

    /// Number of leading characters the committed text shares with `target`.
    public func commonPrefixCount(with target: [Character]) -> Int {
        SimulatedTypingCore.commonPrefixCount(committed, target)
    }

    /// Whether everything on screen is a correct beginning of `target`.
    public func isPrefix(of target: [Character]) -> Bool {
        commonPrefixCount(with: target) == committed.count
    }

    /// The edit that turns the committed text into `target`.
    ///
    /// - Throws: ``TypingError/backspaceLimitExceeded(required:limit:)`` if the revision
    ///   reaches further back than ``maxBackspaces``.
    public func edit(to target: [Character]) throws(TypingError) -> TailEdit {
        let shared = commonPrefixCount(with: target)
        let deleteCount = committed.count - shared
        guard deleteCount <= maxBackspaces else {
            throw .backspaceLimitExceeded(required: deleteCount, limit: maxBackspaces)
        }
        return TailEdit(deleteCount: deleteCount, insertion: String(target[shared...]))
    }

    public func edit(to target: String) throws(TypingError) -> TailEdit {
        try edit(to: Array(target))
    }

    /// Records an action that was carried out on the output.
    public mutating func apply(_ action: TypingAction) {
        switch action {
        case .key(let character): committed.append(character)
        case .backspace: if !committed.isEmpty { committed.removeLast() }
        case .wait: break
        }
    }

    /// Records text that was inserted in one go.
    public mutating func commit(insertion: String) {
        committed.append(contentsOf: insertion)
    }

    /// Forgets the committed text, for example when the caret moves to a new place.
    public mutating func reset(to text: String = "") {
        committed = Array(text)
    }
}
