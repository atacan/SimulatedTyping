#if os(macOS)
import AppKit
import SimulatedTypingCore

/// Types into a text view owned by your own app, through `NSTextInputClient`.
///
/// Needs no permission and works in a sandboxed app. Text goes in at the client's insertion
/// point, and line breaks, tabs and backspaces are sent as the commands the real keys would send.
@MainActor
public final class TextInputOutput: TypingOutput {
    public nonisolated let minimumInterval: Duration = .zero
    private weak var client: (any NSTextInputClient)?

    /// - Parameter client: The text view to type into, for example an `NSTextView`. Held weakly.
    public init(client: any NSTextInputClient) {
        self.client = client
    }

    public func perform(_ action: TypingAction, hold: Duration) async throws {
        guard let client else { throw TypingError.outputUnavailable }
        switch action {
        case .wait:
            return
        case .backspace:
            client.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        case .key(let character):
            if character.isNewline {
                client.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            } else if character == "\t" {
                client.doCommand(by: #selector(NSResponder.insertTab(_:)))
            } else {
                client.insertText(String(character), replacementRange: Self.atInsertionPoint)
            }
        }
        // Keep the rhythm of a real key: the character appears at key down, and the next
        // step waits for key up.
        if hold > .zero {
            try? await Task.sleep(for: hold)
        }
    }

    public func insertImmediately(_ text: String) async throws {
        guard let client else { throw TypingError.outputUnavailable }
        client.insertText(text, replacementRange: Self.atInsertionPoint)
    }

    private static let atInsertionPoint = NSRange(location: NSNotFound, length: 0)
}
#endif
