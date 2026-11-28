# HumanTyping: implementation plan

A Swift package for macOS that types text the way a person does: uneven rhythm, slowdowns on awkward keys, optional typos with backspace corrections, and synthesized key press sounds.

`HumanTyping` is a working name. Rename freely.

## How to use this document

This plan is the brief for a Claude Code session. It is self-contained: the decisions below were made with the package owner and should be treated as settled unless marked **Open**. Work through the milestones in order. Each milestone ends with acceptance criteria; do not start the next one until they pass.

## 1. Purpose and context

The first consumer is the owner's voice control and dictation app for macOS. Today that app inserts a transcript by pasting or by Accessibility insertion. With this package it will type the transcript instead, because:

- typed text feels more alive than a paste, and
- some target apps behave better with key presses than with pasted text.

The app has two transcript modes, and the package must serve both:

- **All at once:** the final transcript arrives after the user stops speaking.
- **Live streaming:** partial transcripts arrive while the user speaks. Partial results can be revised, so already-typed text may need to be backspaced and retyped.

How dictation is triggered in the host app (relevant to held modifier keys, see section 6):

- A global toggle shortcut: press and release to start, press and release to stop.
- Push-to-talk: hold **right Option** while speaking; release to stop and transcribe.
- Voice commands: hold **right Command** while speaking a command.
- Continuous listening mode: voice commands are recognised hands-free. The command "start dictation" switches to dictation recording, which ends on a key press or a few seconds of silence. The microphone is live in this mode (see section 6, microphone feedback).

## 2. Settled decisions

| Area | Decision |
|---|---|
| Platform | macOS 27 minimum. No older OS support. |
| Distribution | Private now, public open source later. Keep the public API clean and free of private dependencies. |
| Dependencies | None beyond Apple frameworks. |
| Output targets | Pluggable. Ship two: system-wide key events and in-app text insertion. |
| Layouts | Any Latin keyboard layout, resolved through the active input source. Unicode injection as a fallback for characters with no key. |
| Speed | Configurable profiles (fast with human rhythm, realistic human) plus an optional time cap. |
| Interruption | The package exposes pause, resume, cancel and flush. The host app decides the policy. |
| Typos | Opt-in via an accuracy setting. Off by default. |
| Sound | Synthesized in code. Several presets. Distinct sounds for space, return and backspace. No bundled or downloaded audio in version 1. |
| Determinism | All randomness comes from a seedable generator. Same text + config + seed gives the same plan. |

## 3. Architecture

One package, layered so that the core has no macOS dependencies and can be tested anywhere.

```
HumanTyping (package)
├── HumanTypingCore      pure Swift: planner, timing, typos, stream reconciler
├── HumanTypingLayout    keyboard layout map (Carbon / TIS / UCKeyTranslate)
├── HumanTypingOutput    TypingOutput protocol + CGEvent and in-app outputs
├── HumanTypingSound     AVAudioEngine synthesizer and presets
└── HumanTyping          TypingSession actor: the public entry point
```

Whether these are separate SwiftPM targets or folders in one target is an implementation choice. Separate targets are preferred for `HumanTypingCore` so it builds and tests on Linux.

### 3.1 Planner (`HumanTypingCore`)

Turns text + configuration + seed into an ordered list of timed actions. It performs no I/O.

```swift
enum TypingAction: Sendable, Equatable {
    case key(Character)        // press and release the key(s) producing this character
    case backspace
    case wait(Duration)        // extra pause not attached to a key
}

struct PlannedStep: Sendable, Equatable {
    var action: TypingAction
    var delayBefore: Duration  // time since the previous step
    var holdDuration: Duration // key down to key up
}
```

The planner needs a description of the physical keyboard (which finger, hand and row each character sits on, and which keys are neighbours). Define this as a protocol in Core (`KeyGeometry`) with a built-in ANSI QWERTY default, so Core stays platform-free. The layout module supplies the real one.

**Timing model**

- Base inter-key interval derived from the speed profile (words per minute, 5 characters per word).
- Jitter drawn from a log-normal distribution, not uniform: human intervals are right-skewed.
- Multipliers for difficulty:
  - same finger on consecutive keys (slowest)
  - same hand, row jump
  - characters needing Shift or Option
  - digits and symbols
  - alternating hands (fastest)
- Pauses: after sentence-ending punctuation, after commas, before long or rare words, occasional longer "thinking" pauses at a configurable rate.
- Bursts: very common short words (the, and, of) typed faster than the base rate.
- Key hold duration varies independently of the interval.
- Time cap: if set, scale intervals so the total fits. If the required scale would go below the output's minimum safe interval, mark the tail of the plan for instant insertion.

**Speed profiles**

Provide presets and allow custom values:

- `.fast`: several hundred WPM with human rhythm. Default for dictation.
- `.realistic`: roughly 40 to 80 WPM.
- `.custom(wpm:variability:)`

**Typo model (opt-in)**

Controlled by `accuracy` in `0...1`, default `1` (no typos).

- Error kinds: adjacent-key substitution, transposed letters, doubled letter, dropped letter, and a small built-in list of commonly misspelled English words.
- Every typo is corrected. The correction happens after 0 to 3 further characters and never later than the end of the word.
- A short pause precedes the backspaces (the "noticing" moment).
- The plan must always end with the exact target text. Add a property test for this.
- The misspellings list is English only. Substitution and transposition errors work for any Latin layout because they use key geometry.

**Stream reconciler**

Keeps track of the text that has been committed to the output and accepts a new target text. Emits the minimal edit at the tail: backspaces back to the common prefix, then new characters.

- Operate on `Character` (grapheme clusters), not UTF-16 units.
- Revisions far from the tail are expensive. Expose a `maxBackspaces` limit; when exceeded, report it to the caller instead of deleting a paragraph.
- The reconciler assumes the caret is at the end of the text it typed. It cannot detect that the user moved the caret. Document this.

### 3.2 Layout map (`HumanTypingLayout`)

- Read the active input source with `TISCopyCurrentKeyboardLayoutInputSource` and its `kTISPropertyUnicodeKeyLayoutData`.
- Walk key codes and modifier combinations (none, Shift, Option, Shift+Option) with `UCKeyTranslate` to build `Character → KeyStroke`.
- Handle dead keys: a character such as `é` may need a two-stroke sequence.
- Provide `KeyGeometry` from the physical key positions. Key codes are positional, so geometry is the same across Latin layouts; only the character on each key changes.
- Rebuild on `kTISNotifySelectedKeyboardInputSourceChanged`.
- Return `nil` for characters with no key, so the output can fall back to Unicode injection.

```swift
struct KeyStroke: Sendable, Equatable {
    var keyCode: UInt16
    var modifiers: KeyModifiers   // shift, option
}
```

### 3.3 Outputs (`HumanTypingOutput`)

```swift
protocol TypingOutput: Sendable {
    /// Smallest interval this output can accept reliably.
    var minimumInterval: Duration { get }
    func perform(_ action: TypingAction, hold: Duration) async throws
    /// Insert text immediately, used by flush and by time-cap overflow.
    func insertImmediately(_ text: String) async throws
}
```

**`CGEventOutput` (system-wide)**

- Requires Accessibility permission. Provide `static func isTrusted(prompt: Bool) -> Bool` wrapping `AXIsProcessTrustedWithOptions`.
- Not usable from a sandboxed app. State this in the docs.
- For each key: post Shift/Option down if needed, key down, hold, key up, modifiers up.
- Set event flags explicitly on every event so a physically held modifier (right Option, right Command) does not leak into the typed character. See section 6.
- Tag every event by writing a package-specific constant into `eventSourceUserData`, and expose that constant publicly so the host app's event taps can recognise and ignore synthetic events.
- Unicode fallback for unmapped characters: `keyboardSetUnicodeString` on a key event with virtual key 0.
- `insertImmediately`: Unicode injection in chunks. Pasteboard-based insertion is out of scope; the host app already has that path.
- Before typing, check `IsSecureEventInputEnabled()`. If secure input is on, throw a specific error so the host can fall back.

**`TextInputOutput` (in-app)**

- Targets an `NSTextInputClient` (for example an `NSTextView`) owned by the host app.
- `key` maps to `insertText(_:replacementRange:)`, `backspace` to `deleteBackward`.
- Runs on the main actor. No permissions needed and sandbox-safe.

### 3.4 Sound (`HumanTypingSound`)

```swift
protocol KeySoundPlayer: Sendable {
    func play(_ kind: KeySoundKind)
    var isMuted: Bool { get set }
    var volume: Float { get set }
}

enum KeySoundKind: Sendable { case letter, space, returnKey, backspace, modifier }
```

- `AVAudioEngine` with a small pool of `AVAudioPlayerNode`s so overlapping clicks do not cut each other off.
- Pre-render buffers at init. Per preset, render several variants per `KeySoundKind` and pick one at random with slight pitch and gain variation, so repeated keys do not sound identical.
- Synthesis recipe (starting point, tune by ear): a short filtered noise burst for the impact plus a damped sine or two for the body, with a fast exponential decay. Add a quieter second transient for key release.
- Presets for version 1: `softLaptop`, `mechanical`, `typewriter`.
- Start the engine lazily and stop it after an idle period.
- Sound is triggered by the session at key-down time. Sound randomness uses its own generator so it never changes the typing plan.
- Sound must be optional. A session without a sound player is the default.

### 3.5 Session (`HumanTyping`)

The public entry point. An actor that owns a planner, an output, an optional sound player and a clock.

```swift
public actor TypingSession {
    public init(
        output: any TypingOutput,
        configuration: TypingConfiguration = .init(),
        sound: (any KeySoundPlayer)? = nil,
        clock: any Clock<Duration> = ContinuousClock()
    )

    // All at once
    public func type(_ text: String) async throws

    // Streaming
    public func setTarget(_ text: String)   // replaces the desired full text; reconciler computes the edit
    public func finish() async throws       // returns when output matches the target

    // Control
    public func pause()
    public func resume()
    public func cancel()                    // stop; leave text as typed so far
    public func flush() async throws        // insert everything remaining immediately

    public nonisolated var events: AsyncStream<TypingEvent> { get }
}

public struct TypingConfiguration: Sendable {
    public var speed: SpeedProfile = .fast
    public var accuracy: Double = 1.0
    public var maxDuration: Duration? = nil
    public var seed: UInt64? = nil          // nil = random seed
    public var modifierPolicy: ModifierPolicy = .override
    public var maxBackspaces: Int = 80
}
```

Treat the signatures above as a sketch. Adjust for Swift 6 strict concurrency as needed, and keep the shape: one session object, async calls, explicit control methods, an event stream.

Behaviour rules:

- `cancel` must never leave an uncorrected typo. If cancelled mid-typo, finish the correction first (instantly, without delays), then stop.
- `flush` computes the remaining correct text and calls `insertImmediately`, after first undoing any pending typo.
- `pause` takes effect between steps, never between a key down and its key up.
- In streaming mode, `setTarget` during a typo correction is queued until the correction completes.
- Respect Swift task cancellation: treat it as `cancel`.

## 4. Testing strategy

- **Core:** unit tests with a seeded generator and a virtual clock. No real sleeping. Include:
  - determinism: same inputs give an identical plan
  - property test: replaying any plan (including typos) against an in-memory text buffer yields exactly the target text
  - time cap: total planned duration never exceeds the cap
  - reconciler: random sequences of target revisions always converge to the final target
  - statistical sanity: mean WPM of a long plan lands near the profile's WPM
- **Outputs:** a `RecordingOutput` test double that logs actions and maintains a text buffer. Use it for all session tests.
- **CGEvent and sound:** cannot be meaningfully unit tested. Cover them with the demo app and a manual checklist (TextEdit, Notes, Safari text field, Terminal, VS Code, Slack or another Electron app, a password field).

## 5. Milestones

### M1. Planner core

- Package scaffold, Swift 6 language mode, `HumanTypingCore` target with tests.
- Seedable random generator (for example SplitMix64 or xoshiro256**).
- `KeyGeometry` with the built-in ANSI QWERTY default.
- Timing model, speed profiles, time cap.
- `RecordingOutput` and virtual clock test helpers.

**Done when:** the Core tests in section 4 (except typo and reconciler tests) pass, and Core builds without importing any Apple framework.

### M2. System-wide typing

- Layout map with dead-key support and input-source change handling.
- `CGEventOutput` with event tagging, explicit flags and Unicode fallback.
- Accessibility permission helper.
- Minimal `TypingSession.type(_:)`.
- Demo app (SwiftUI, not sandboxed): a text box, a "type into frontmost app after 3 seconds" button, speed and seed controls.
- Measure the smallest reliable inter-key interval in each app on the manual checklist and set `minimumInterval` from the results.

**Done when:** the demo app types a pangram and a paragraph with accented characters correctly into every checklist app, on a US layout and on at least one non-US Latin layout.

### M3. Session control

- `pause`, `resume`, `cancel`, `flush`, task cancellation, event stream.
- Time cap overflow to `insertImmediately`.
- Modifier policy (section 6).
- Secure input detection and a typed error.

**Done when:** session tests pass against `RecordingOutput`, and typing while physically holding right Option and right Command produces correct text in the demo app.

### M4. Sound

- `AVAudioEngine` player, three presets, per-kind variants, mute and volume.
- Demo app controls for preset, volume and mute.

**Done when:** sound stays in sync with visible characters at `.fast` speed, no clicks are dropped or cut off, and the engine stops when idle.

### M5. Streaming and in-app output

- Stream reconciler, `setTarget`, `finish`, `maxBackspaces`.
- `TextInputOutput`.
- Demo app mode that replays a scripted sequence of partial transcripts with revisions.

**Done when:** reconciler property tests pass and the scripted replay ends with the exact final text in both outputs.

### M6. Typos

- Typo model, accuracy setting, misspellings list.
- The cancel and flush rules for pending typos.

**Done when:** the "plan always yields the target text" property test passes with accuracy values across the range, and cancelling at every step index of a typo-heavy plan never leaves an error in the buffer.

### M7. Integration and release preparation

- Integrate into the dictation app behind a preference: paste, type all at once, or type live.
- Tune timing constants and sound presets by feel.
- DocC documentation, README, licence, and a pass over the public API before open-sourcing.

## 6. Risks and required handling

**Held modifier keys.** With push-to-talk, right Option or right Command can still be physically down when streamed typing begins. Without handling, Option turns letters into symbols and Command turns them into shortcuts, which can be destructive. `ModifierPolicy`:

- `.override` (default): set flags explicitly on every synthetic event so held modifiers are ignored. Verify in M3 that this is sufficient in each checklist app.
- `.waitForRelease`: poll modifier state and delay typing until no modifiers are held.

If `.override` proves unreliable in any tested app, make `.waitForRelease` the default and document why.

**Microphone feedback.** In continuous listening mode the microphone is live while text is typed. Key sounds from the speakers can reach the microphone and disturb recognition. The package provides `isMuted`; the host app should mute key sounds while listening unless output is going to headphones or echo cancellation is active. This is the host's decision, not the package's.

**Event rate.** Some apps, especially Electron and web views, drop or reorder key events sent too quickly. Measure in M2 and enforce `minimumInterval` in the session, even when a time cap asks for more speed.

**Secure input.** Password fields and some terminals enable secure event input, which blocks synthetic events. Detect and throw; never fail silently.

**Caret movement.** If the user clicks elsewhere or types during a session, synthetic keys go to the new location, and stream revisions will backspace the wrong text. The package cannot detect this through `CGEvent` alone. The host app is responsible for calling `pause`, `cancel` or `flush` when it sees real user input. The event tag from section 3.3 lets it tell real input from synthetic input.

**Autocorrect and autocomplete in the target app.** The target may alter typed text (smart quotes, autocorrect, bracket pairing in code editors). This breaks the stream reconciler's assumption about what is on screen. Version 1 documents this limitation; it does not solve it.

**macOS 27 behaviour.** Not yet verified whether macOS 27 changed event posting, Accessibility trust or the TIS/`UCKeyTranslate` APIs (the latter are Carbon-era). Check Apple's current documentation and release notes at the start of M2, before writing the layout map and output.

## 7. Out of scope for version 1

- Non-Latin scripts and input methods (CJK, Arabic, and so on), beyond the Unicode fallback.
- Recorded, bundled or downloadable sound packs, and user-supplied audio files. The `KeySoundPlayer` protocol leaves room for these.
- iOS, iPadOS and Mac Catalyst.
- Mouse simulation, shortcuts and non-text keys other than backspace and return.
- Detecting or defeating bot detection. The goal is a pleasant typing feel, not impersonation.

## 8. Open items

- **Package name.** `HumanTyping` is a placeholder.
- **Unicode fallback visibility.** Unicode-injected characters do not look like real key presses to the target app. Acceptable for emoji and rare symbols; revisit if a target app mishandles them.
- **Default speed.** `.fast` is assumed as the default for dictation. Confirm the actual WPM value during M7 tuning.
