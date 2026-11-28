import SimulatedTypingCore
import Testing

let pangram = "The quick brown fox jumps over the lazy dog."
let paragraph = """
    Typing is a rhythm more than a speed. Some words fall out of the hands at once, and \
    others, the awkward ones, need a moment of thought. It's 9:41 on a Tuesday; we received \
    42 separate letters, and until tomorrow nobody will definitely answer them! Why? Because \
    the government office is closed.
    Second line: (brackets), "quotes" & symbols like #, $ and % are slower.
    """

func makePlan(
    _ text: String, _ configuration: TypingConfiguration = .init(), seed: UInt64 = 1,
    minimumInterval: Duration = .zero
) -> TypingPlan {
    var generator = SeededGenerator(seed: seed)
    return TypingPlanner(configuration: configuration)
        .plan(text, minimumInterval: minimumInterval, using: &generator)
}

@Suite struct PlannerTests {
    @Test func sameInputsGiveTheSamePlan() {
        let configuration = TypingConfiguration(speed: .realistic, accuracy: 0.9)
        #expect(makePlan(paragraph, configuration, seed: 7) == makePlan(paragraph, configuration, seed: 7))
        #expect(makePlan(paragraph, configuration, seed: 7) != makePlan(paragraph, configuration, seed: 8))
    }

    @Test func planWithoutTyposIsOneKeyPerCharacter() {
        let plan = makePlan(paragraph)
        let keys = plan.steps.compactMap { if case .key(let c) = $0.action { c } else { nil } }
        #expect(keys == Array(paragraph))
        #expect(!plan.steps.contains { $0.action == .backspace })
        #expect(plan.immediateTail.isEmpty)
    }

    @Test(arguments: [0.0, 0.3, 0.6, 0.85, 0.95, 0.99, 1.0])
    func replayAlwaysYieldsTheTarget(accuracy: Double) {
        for seed in 0..<40 as Range<UInt64> {
            let configuration = TypingConfiguration(speed: .realistic, accuracy: accuracy)
            let plan = makePlan(paragraph, configuration, seed: seed)
            #expect(plan.replay() == paragraph, "accuracy \(accuracy), seed \(seed)")
        }
    }

    @Test func typosAppearAndAreCorrectedWithinTheWord() {
        let plan = makePlan(paragraph, TypingConfiguration(accuracy: 0.85), seed: 3)
        #expect(plan.steps.contains { $0.action == .backspace })

        // Whenever a non-letter is typed, everything before it must already be correct.
        var buffer: [Character] = []
        let target = Array(paragraph)
        for step in plan.steps {
            switch step.action {
            case .key(let character):
                if !character.isLetter, character != "'" {
                    #expect(buffer.elementsEqual(target.prefix(buffer.count)))
                }
                buffer.append(character)
            case .backspace: buffer.removeLast()
            case .wait: break
            }
        }
    }

    @Test func emptyTextGivesAnEmptyPlan() {
        #expect(makePlan("").steps.isEmpty)
        #expect(makePlan("", TypingConfiguration(accuracy: 0.5, maxDuration: .seconds(1))).replay() == "")
    }

    @Test func handlesEmojiAndCombiningCharacters() {
        let text = "Cafe\u{301} 👨‍👩‍👧 naïve 🇹🇷 ok"
        for seed in 0..<20 as Range<UInt64> {
            #expect(makePlan(text, TypingConfiguration(accuracy: 0.7), seed: seed).replay() == text)
        }
    }

    @Test(arguments: [SpeedProfile.fast, .realistic, .custom(wpm: 120, variability: 0.25)])
    func averageSpeedIsNearTheProfile(speed: SpeedProfile) {
        let text = String(repeating: paragraph + " ", count: 30)
        var total = 0.0
        let seeds: Range<UInt64> = 0..<5
        for seed in seeds {
            let plan = makePlan(text, TypingConfiguration(speed: speed), seed: seed)
            let minutes = Double(plan.duration.components.seconds) / 60
            total += Double(text.count) / 5 / minutes
        }
        let wpm = total / Double(seeds.count)
        #expect(abs(wpm - speed.wordsPerMinute) / speed.wordsPerMinute < 0.1, "measured \(wpm) WPM")
    }

    @Test func awkwardTransitionsAreSlowerOnAverage() {
        // "decede" stays on one finger; "dkdkdk" alternates hands.
        func mean(_ text: String) -> Double {
            let configuration = TypingConfiguration(speed: .custom(wpm: 60, variability: 0))
            let plan = makePlan(String(repeating: text, count: 50), configuration)
            return Double(plan.duration.components.attoseconds) + Double(plan.duration.components.seconds) * 1e18
        }
        #expect(mean("decede") > mean("dkdkdk") * 1.3)
    }

    @Test func keysAreReleasedBeforeTheNextOneGoesDown() {
        let plan = makePlan(paragraph, TypingConfiguration(speed: .fast, accuracy: 0.9))
        for step in plan.steps {
            #expect(step.delayBefore >= .zero)
            #expect(step.holdDuration >= .zero)
        }
    }
}

@Suite struct TimeCapTests {
    @Test(arguments: [0.0, 0.01, 0.5, 2, 10, 60, 600], [1.0, 0.8])
    func planNeverExceedsTheCap(seconds: Double, accuracy: Double) {
        let cap = Duration.seconds(seconds)
        for minimum in [Duration.zero, .milliseconds(8)] {
            for seed in 0..<10 as Range<UInt64> {
                let configuration = TypingConfiguration(speed: .realistic, accuracy: accuracy, maxDuration: cap)
                let plan = makePlan(paragraph, configuration, seed: seed, minimumInterval: minimum)
                #expect(plan.duration <= cap)
                #expect(plan.replay() == paragraph)
            }
        }
    }

    @Test func generousCapChangesNothing() {
        let free = makePlan(pangram, TypingConfiguration(speed: .realistic))
        let capped = makePlan(pangram, TypingConfiguration(speed: .realistic, maxDuration: .seconds(3600)))
        #expect(free == capped)
    }

    @Test func tightCapSpeedsUpWithoutAnImmediateTail() {
        let plan = makePlan(pangram, TypingConfiguration(speed: .realistic, maxDuration: .seconds(1)))
        #expect(plan.immediateTail.isEmpty)
        #expect(plan.duration > .milliseconds(990))
    }

    @Test func capBelowTheMinimumIntervalLeavesATail() {
        let configuration = TypingConfiguration(speed: .realistic, maxDuration: .milliseconds(100))
        let plan = makePlan(pangram, configuration, minimumInterval: .milliseconds(10))
        #expect(!plan.immediateTail.isEmpty)
        #expect(!plan.steps.isEmpty)
        #expect(plan.replay() == pangram)
    }

    @Test func minimumIntervalIsRespected() {
        let minimum = Duration.milliseconds(20)
        let configuration = TypingConfiguration(speed: .custom(wpm: 2000, variability: 0.3), accuracy: 0.9)
        let plan = makePlan(paragraph, configuration, minimumInterval: minimum)
        var sinceDown: Duration?
        for step in plan.steps {
            if case .wait = step.action {
                sinceDown = sinceDown.map { $0 + step.duration }
                continue
            }
            if let elapsed = sinceDown {
                #expect(elapsed + step.delayBefore >= minimum - .nanoseconds(1))
            }
            sinceDown = step.holdDuration
        }
    }
}

@Suite struct GeometryTests {
    let geometry = GridKeyGeometry.ansiQWERTY

    @Test func fingersAndHands() {
        #expect(geometry.placement(of: "f")?.key.finger == .index)
        #expect(geometry.placement(of: "f")?.key.hand == .left)
        #expect(geometry.placement(of: "p")?.key.finger == .pinky)
        #expect(geometry.placement(of: "p")?.key.hand == .right)
        #expect(geometry.placement(of: "6")?.key.hand == .right)
        #expect(geometry.placement(of: "A")?.modifiers == .shift)
        #expect(geometry.placement(of: " ")?.key == .space)
        #expect(geometry.placement(of: "é") == nil)
    }

    @Test func neighborsAreAdjacentLettersOnTheSameLayer() {
        #expect(Set(geometry.neighbors(of: "g")) == ["f", "h", "t", "y", "v", "b"])
        #expect(Set(geometry.neighbors(of: "G")) == ["F", "H", "T", "Y", "V", "B"])
        #expect(Set(geometry.neighbors(of: "q")) == ["w", "a"])
        #expect(geometry.neighbors(of: " ").isEmpty)
    }
}
