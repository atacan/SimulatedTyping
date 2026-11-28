/// One entry of the manual checklist: a text, the settings to type it with, what to do and
/// what should happen.
struct Scenario: Identifiable, Hashable {
    enum Action {
        case type, stream, rate
    }

    var name: String
    /// What the tester does.
    var steps: String
    /// What a pass looks like.
    var expect: String
    var text: String
    var action = Action.type
    var speed = SpeedChoice.fast
    var accuracy = 1.0
    var timeCap: Double?
    /// Whether the typed result should equal the text, so it can be checked automatically.
    var verifies = true

    var id: String { name }

    /// The text that should be on screen afterwards.
    var expectedResult: String {
        switch action {
        case .type: text
        case .stream: Self.streamScript.last ?? ""
        case .rate: Self.ratePattern
        }
    }

    static let all: [Scenario] = [
        Scenario(
            name: "1. Basics: pangram",
            steps: "Press Run, then click into an empty document in the target app.",
            expect: "The sentence arrives exactly, quickly, with an uneven human rhythm.",
            text: "The quick brown fox jumps over the lazy dog."
        ),
        Scenario(
            name: "2. Paragraph at human speed",
            steps: "Press Run and click into the target app. Watch the rhythm.",
            expect: "Pauses after sentences and commas, slower digits and symbols, a line break in the middle. Text is exact.",
            text: """
                Typing is a rhythm more than a speed. Some words fall out of the hands at once, and others, \
                the awkward ones, need a moment of thought. We received 42 separate letters at 9:41; until \
                tomorrow nobody will definitely answer them! Why? Because the office is closed.
                Second line: (brackets), "quotes" & symbols like #, $ and % are slower.
                """,
            speed: .realistic
        ),
        Scenario(
            name: "3. Every ASCII key",
            steps: "Run once on a US layout and once on another Latin layout (German, French, Spanish…).",
            expect: "Every character arrives exactly, whichever layout is active. This exercises Shift, Option and, on non-US layouts, characters that sit on different keys.",
            text: """
                abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789
                ` ~ ! @ # $ % ^ & * ( ) - _ = + [ ] { } \\ | ; : ' " , . < > / ?
                """
        ),
        Scenario(
            name: "4. Accents and dead keys",
            steps: "Run on a US layout (accents need two key presses there) and on a non-US Latin layout.",
            expect: "All accented letters arrive exactly. No stray accent marks, no missing letters.",
            text: "Señor Müller ate crème brûlée in a café in Zürich: voilà! Ça coûte 12 €, naïve façade, Ångström, smørrebrød, über, El Niño, À bientôt."
        ),
        Scenario(
            name: "5. Emoji and symbols without a key",
            steps: "Press Run and click into the target app.",
            expect: "Every emoji and symbol arrives intact, including the flag and the family (each is one character).",
            text: "No key for these: 👍 🎉 → ✓ ½ 🇹🇷 👨‍👩‍👧 日本語 done."
        ),
        Scenario(
            name: "6. Typos and corrections",
            steps: "Press Run and watch. Run it a few times; each run makes different mistakes unless a seed is fixed.",
            expect: "Wrong letters appear, a short pause follows, they are backspaced and retyped. Mistakes are fixed before the word ends. The final text is exact.",
            text: "Because their friend definitely received the separate letters, the government will probably answer until tomorrow. Which weird business address was different? I really believe it happened already.",
            speed: .realistic,
            accuracy: 0.85
        ),
        Scenario(
            name: "7. Streaming with revisions",
            steps: "Press Run and click into the target app. Partial transcripts arrive every 450 ms and some revise earlier words.",
            expect: "Text is backspaced and retyped where it was revised (\"I scream\" becomes \"Ice cream\", \"grey\" becomes \"great\"). It ends with exactly: \(streamScript.last ?? "")",
            text: streamScript.joined(separator: "\n"),
            action: .stream
        ),
        Scenario(
            name: "8. Pause, resume, flush, cancel",
            steps: "Set the destination to \"This window\" (clicking a button here would take keyboard focus away from another app). Press Run, then Pause, wait, Resume. Run again and press Flush. Run again and press Cancel.",
            expect: "Pause stops between keys and Resume continues. Flush makes the rest appear at once and the text is complete. Cancel stops and what is on screen is a clean beginning of the text, with no half-corrected typo.",
            text: "This sentence is long enough to give you time to press the buttons. Their friend received the separate letters, and the government will definitely answer tomorrow. Keep going, keep going, there is still more to type before the end of this sample arrives.",
            speed: .realistic,
            accuracy: 0.9
        ),
        Scenario(
            name: "9. Held modifiers",
            steps: "Use an empty TextEdit document. Press Run, click into it, and while it types hold RIGHT OPTION for a few seconds, release, then hold RIGHT COMMAND for a few seconds. Try both \"Held modifiers\" settings. The text has no spaces and only letters whose Command shortcuts are harmless in TextEdit.",
            expect: "With \"Override\": the text keeps arriving unchanged, no symbols such as ∫ ˆ ¨ © ∆ and no shortcuts firing. With \"Wait for release\": typing stops while a modifier is held and continues after. If Override lets anything through, note which app and which key.",
            text: "blueridgejellybridgeguidedukeyieldbigbirdierubygluedjudgeelderlikelybikeridedeerjuryberrygirdleburiedbulkydryriddlegildedeagle",
            speed: .realistic
        ),
        Scenario(
            name: "10. Password field (secure input)",
            steps: "Press Run, then click into a password field (any website login form, or enable Terminal > Secure Keyboard Entry and click into Terminal).",
            expect: "Nothing is typed. The status line here says secure input is on.",
            text: "this-must-not-be-typed",
            verifies: false
        ),
        Scenario(
            name: "11. Time cap",
            steps: "Press Run and click into the target app. The cap is 3 seconds for a text that would take about a minute.",
            expect: "It types as fast as the app allows for about 3 seconds, then the rest appears at once. The text is exact.",
            text: """
                A time cap keeps long transcripts from taking forever. The session speeds up to fit, and when \
                even the fastest safe typing would not finish in time, it types what it can and inserts the \
                remainder in one go. The reader still sees the text come alive, and nobody waits a minute \
                for a paragraph that was already finished the moment the speaker stopped talking.
                """,
            speed: .realistic,
            timeCap: 3
        ),
        Scenario(
            name: "12. Sound check",
            steps: "Turn key sounds on. Run once per preset, with destination \"This window\" so you can watch and listen together. Then run at Fast speed.",
            expect: "Each click lands with its character. Space, return and backspace sound different from letters. Nothing crackles or cuts off, and fast runs do not smear. The typewriter rings a bell on each new line.",
            text: """
                One line, then return.
                Their friend received a second line.
                A third one, definitely the last.
                """,
            speed: .realistic,
            accuracy: 0.88
        ),
        Scenario(
            name: "13. Rate test",
            steps: "Set \"Milliseconds per key\" below, press Run and click into the target app. Then select all, copy, and press \"Check clipboard\". Lower the value until the check fails; note the smallest value that passes for each app.",
            expect: "The pattern arrives complete and in order. The smallest passing value across all apps is the right minimum interval for the package.",
            text: ratePattern,
            action: .rate
        ),
    ]

    static let streamScript = [
        "I",
        "I scream",
        "Ice cream",
        "Ice cream is",
        "Ice cream is grey",
        "Ice cream is great",
        "Ice cream is great, and",
        "Ice cream is great, and so is",
        "Ice cream is great, and so his cake",
        "Ice cream is great, and so is cake.",
        "Ice cream is great, and so is cake. Let's",
        "Ice cream is great, and so is cake. Let's eat sum",
        "Ice cream is great, and so is cake. Let's eat some tomorrow.",
    ]

    static let ratePattern = String(repeating: "abcdefghijklmnopqrstuvwxyz0123456789 ", count: 6)
}
