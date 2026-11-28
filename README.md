# SimulatedTyping

A Swift package for macOS that types text the way a person does: uneven rhythm, slowdowns on awkward keys, optional typos with backspace corrections, and synthesized key sounds.

Requires macOS 27 and Swift 6.2. No dependencies beyond Apple frameworks.

## Installation

```swift
.package(name: "SimulatedTyping", path: "../SimulatedTyping")
// ...
.product(name: "SimulatedTyping", package: "SimulatedTyping")
```

## Usage

```swift
import SimulatedTyping

// Type into whichever app has keyboard focus (needs the Accessibility permission).
guard CGEventOutput.isTrusted(prompt: true) else { return }
let session = TypingSession.systemWide(
    configuration: TypingConfiguration(speed: .fast),
    sound: SynthesizedKeySoundPlayer(preset: .softLaptop)
)
try await session.type("Hello, world.")
```

Streaming, where partial transcripts arrive and may be revised:

```swift
await session.setTarget("I scream")
await session.setTarget("Ice cream is")        // backspaces "I scream", retypes
await session.setTarget("Ice cream is great.")
try await session.finish()                     // returns when the screen matches
```

Control, from anywhere:

```swift
await session.pause()
await session.resume()
await session.cancel()          // stop; any typo on screen is removed first
try await session.flush()       // insert everything that remains in one go
for await event in session.events { … }
```

Typing into a text view in your own app needs no permission and works sandboxed:

```swift
let session = TypingSession.inApp(client: textView)
```

### Configuration

| Setting | Default | Meaning |
|---|---|---|
| `speed` | `.fast` (300 WPM) | `.fast`, `.realistic` (60 WPM) or `.custom(wpm:variability:)` |
| `accuracy` | `1.0` | Chance a letter is right first time. Below 1, typos appear and are always corrected. |
| `maxDuration` | `nil` | Time cap. Typing speeds up to fit; what still does not fit is inserted in one go. |
| `seed` | `nil` | Same text, configuration and seed give the same plan. |
| `maxBackspaces` | `80` | Largest streamed revision the session will carry out. |
| `timing`, `typos` | | The constants of the timing and typo models, for tuning. |

`CGEventOutput.Configuration` holds what is specific to key events: `modifierPolicy` (`.override` or `.waitForRelease`), `minimumInterval`, and so on.

## Structure

| Module | Contents |
|---|---|
| `SimulatedTypingCore` | Pure Swift: `TypingPlanner`, timing and typo models, `StreamReconciler`, `TypingSession`, and the protocols `TypingOutput`, `KeySoundPlayer`, `KeyGeometry`. |
| `SimulatedTypingLayout` | `KeyboardLayout`: character to key strokes for the active input source, including dead keys. |
| `SimulatedTypingOutput` | `CGEventOutput` (system-wide) and `TextInputOutput` (`NSTextInputClient`). |
| `SimulatedTypingSound` | `SynthesizedKeySoundPlayer` with the presets `softLaptop`, `mechanical`, `typewriter`. |
| `SimulatedTyping` | Re-exports all of the above and adds `TypingSession.systemWide` and `.inApp`. |
| `SimulatedTypingTestSupport` | `RecordingOutput` and `VirtualClock`, for testing code that uses a session. |

## What the host app must handle

- **Real user input during typing.** If the user clicks elsewhere or types, synthetic keys follow the caret and streamed revisions will backspace the wrong text. The package cannot see this. Call `pause`, `cancel` or `flush` when your event tap sees real input. Every event from `CGEventOutput` carries `CGEventOutput.syntheticEventTag` in `eventSourceUserData`, so you can tell them apart.
- **Text the target app changes.** Autocorrect, smart quotes and bracket pairing break the assumption that the screen shows what was typed. Version 1 does not detect this.
- **Secure input.** In password fields and terminals with secure keyboard entry, `type` and `finish` throw `TypingError.secureInputEnabled`. Fall back to another insertion path.
- **Microphone feedback.** With a live microphone, set `isMuted` on the sound player unless output goes to headphones.
- **One session per text.** A session remembers what it typed. Create a new one, or call `reset()`, for each new utterance or caret position.

## Demo app

```sh
swift run --package-path Demo     # uses the terminal's Accessibility permission
Demo/make-app.sh                  # or build Demo/build/SimulatedTypingDemo.app with its own permission
```

The demo is a guided checklist. Pick a scenario: it loads a sample text and the right settings, and tells you what to do and what a pass looks like. Press Run, click into the target app within three seconds, and watch.

To check the result, select all and copy in the target app, then press **Check clipboard**: the demo compares it with what should have been typed and shows where they differ. With the destination "This window" the check happens by itself.

## Manual checklist

Key events and sound cannot be unit tested. Run the scenarios in each of these apps: TextEdit, Notes, a Safari text field, Terminal, VS Code, Slack (or another Electron app). Scenarios 3 and 4 also on a second Latin layout.

| Scenario | Checks |
|---|---|
| 1. Basics: pangram | Typing works at all |
| 2. Paragraph at human speed | Rhythm, punctuation, digits, a line break |
| 3. Every ASCII key | Shift and Option layers, non-US layouts |
| 4. Accents and dead keys | Two-stroke accents |
| 5. Emoji and symbols without a key | Unicode injection |
| 6. Typos and corrections | Mistakes appear and are fixed |
| 7. Streaming with revisions | Backspace and retype on revised partials |
| 8. Pause, resume, flush, cancel | Session control |
| 9. Held modifiers | Right Option and right Command held while typing |
| 10. Password field | Secure input is detected, nothing is typed |
| 11. Time cap | Speeds up, then inserts the rest at once |
| 12. Sound check | Sync, presets, distinct space, return and backspace |
| 13. Rate test | Smallest interval each app handles; sets `CGEventOutput.Configuration.minimumInterval` (default 2 ms; TextEdit and an Electron app passed at 1 ms) |

## Tests

```sh
swift test
SIMULATEDTYPING_AUDIO_TESTS=1 swift test --filter KeySoundPlayerTests   # plays a few clicks
```
