#if os(macOS)
import AppKit
import SimulatedTypingCore
import SimulatedTypingLayout
import SimulatedTypingOutput

extension TypingSession {
    /// A session that types into whichever app has keyboard focus, using the active keyboard layout.
    ///
    /// Requires the Accessibility permission; see ``CGEventOutput/isTrusted(prompt:)``.
    @MainActor
    public static func systemWide(
        configuration: TypingConfiguration = .init(),
        output: CGEventOutput.Configuration = .init(),
        sound: (any KeySoundPlayer)? = nil
    ) -> TypingSession {
        let layout = KeyboardLayoutProvider()
        return TypingSession(
            output: CGEventOutput(layout: layout, configuration: output),
            configuration: configuration,
            geometry: layout,
            sound: sound
        )
    }

    /// A session that types into a text view in your own app. Needs no permission.
    @MainActor
    public static func inApp(
        client: any NSTextInputClient,
        configuration: TypingConfiguration = .init(),
        sound: (any KeySoundPlayer)? = nil
    ) -> TypingSession {
        let layout = KeyboardLayoutProvider()
        return TypingSession(
            output: TextInputOutput(client: client),
            configuration: configuration,
            geometry: layout,
            sound: sound
        )
    }
}
#endif
