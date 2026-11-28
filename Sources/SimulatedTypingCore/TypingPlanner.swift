/// Turns text, a configuration and a random generator into a timed ``TypingPlan``.
///
/// The planner performs no I/O and has no clock. Given the same inputs and a generator in
/// the same state, it returns the same plan.
public struct TypingPlanner: Sendable {
    public var configuration: TypingConfiguration
    public var geometry: any KeyGeometry

    public init(configuration: TypingConfiguration = .init(), geometry: any KeyGeometry = .ansiQWERTY) {
        self.configuration = configuration
        self.geometry = geometry
    }

    /// Plans typing `text` from scratch.
    ///
    /// - Parameter minimumInterval: The smallest time between two key presses the output accepts.
    public func plan<G: RandomNumberGenerator>(
        _ text: String, minimumInterval: Duration = .zero, using generator: inout G
    ) -> TypingPlan {
        plan(edit: TailEdit(insertion: text), minimumInterval: minimumInterval, using: &generator)
    }

    /// Plans an edit at the end of existing text: backspaces first, then the insertion.
    ///
    /// - Parameters:
    ///   - precedingCharacter: The character that will sit just before the insertion, if any.
    ///     It sets the context for the first key's timing.
    ///   - minimumInterval: The smallest time between two key presses the output accepts.
    ///   - context: The whole text the edit belongs to, from which the language is recognised.
    ///     Defaults to the insertion, which may be too short to tell.
    public func plan<G: RandomNumberGenerator>(
        edit: TailEdit,
        precedingCharacter: Character? = nil,
        minimumInterval: Duration = .zero,
        context: String? = nil,
        using generator: inout G
    ) -> TypingPlan {
        let target = Array(edit.insertion)
        var words = WordMap(target)
        let language: LanguageProfile
        if let context {
            let characters = Array(context)
            language = LanguageProfile.best(
                for: characters, words: WordMap(characters).words, among: configuration.languages
            ) ?? LanguageProfile(code: "")
        } else {
            language = LanguageProfile.best(for: target, words: words.words, among: configuration.languages)
                ?? LanguageProfile(code: "")
        }
        words.markCommon(language.commonWords)

        var raw: [RawAction] = []
        if edit.deleteCount > 0 {
            raw.append(.notice)
            raw.append(contentsOf: repeatElement(.backspace, count: edit.deleteCount))
        }
        let typos = TypoModel(
            errorRate: 1 - min(1, max(0, configuration.accuracy)),
            parameters: configuration.typos,
            language: language,
            geometry: geometry
        )
        raw.append(contentsOf: typos.actions(for: target, words: words, using: &generator))

        var drafts = time(
            raw, target: target, words: words, deleteCount: edit.deleteCount,
            precedingCharacter: precedingCharacter, using: &generator
        )
        let floor = max(0, minimumInterval.inSeconds)
        Self.enforce(minimumInterval: floor, on: &drafts)

        guard let cap = configuration.maxDuration else {
            return TypingPlan(steps: drafts.map(\.step))
        }

        let total = drafts.reduce(0) { $0 + $1.delay + $1.length }
        let limit = max(0, cap.inSeconds)
        if total > limit {
            let scale = limit / total * (1 - 1e-9)
            for index in drafts.indices {
                drafts[index].delay *= scale
                drafts[index].length *= scale
            }
            Self.enforce(minimumInterval: floor, on: &drafts)
        }
        return Self.cut(drafts, at: cap, target: target, deleteCount: edit.deleteCount)
    }
}

// MARK: - Timing

/// A step while its timing is still being worked out, in seconds.
private struct Draft {
    enum Kind: Equatable {
        case key(Character), backspace, wait
    }

    var kind: Kind
    var delay: Double
    /// Hold time for keys, pause length for waits.
    var length: Double
    /// If the screen shows a correct beginning of the target after this step, how many
    /// characters of it. `nil` in the middle of a typo or of the initial deletions.
    var cleanCount: Int?

    var isPress: Bool { kind != .wait }

    var step: PlannedStep {
        switch kind {
        case .key(let character):
            PlannedStep(action: .key(character), delayBefore: .seconds(delay), holdDuration: .seconds(length))
        case .backspace:
            PlannedStep(action: .backspace, delayBefore: .seconds(delay), holdDuration: .seconds(length))
        case .wait:
            PlannedStep(action: .wait(.seconds(length)), delayBefore: .seconds(delay))
        }
    }
}

extension TypingPlanner {
    private func time<G: RandomNumberGenerator>(
        _ raw: [RawAction],
        target: [Character],
        words: WordMap,
        deleteCount: Int,
        precedingCharacter: Character?,
        using generator: inout G
    ) -> [Draft] {
        let timing = configuration.timing
        let speed = configuration.speed
        let base = 60 / (speed.wordsPerMinute * 5)
        let keyInterval = base * timing.calibration
        let medianHold = min(
            max(base * timing.holdFraction, timing.holdRange.lowerBound.inSeconds),
            timing.holdRange.upperBound.inSeconds
        )

        var drafts: [Draft] = []
        drafts.reserveCapacity(raw.count + raw.count / 8)

        // Index of the press directly before the one being timed, if no wait came between.
        var lastPress: Int?
        var previous = precedingCharacter
        // The last non-whitespace character before the current run of whitespace.
        var gapOrigin: Character?

        // A model of the screen, relative to the insertion point, to find clean cut points.
        var onScreen = 0
        var correctCount = 0
        var deletesLeft = deleteCount

        func cleanCount() -> Int? {
            deletesLeft == 0 && onScreen == correctCount ? correctCount : nil
        }
        func appendPress(_ kind: Draft.Kind, interval: Double, hold: Double) {
            var delay = interval
            if let last = lastPress {
                // A key is released before the next one goes down.
                drafts[last].length = min(drafts[last].length, interval * 0.7)
                delay = interval - drafts[last].length
            } else if drafts.isEmpty, precedingCharacter == nil {
                delay = 0
            }
            drafts.append(Draft(kind: kind, delay: delay, length: hold, cleanCount: cleanCount()))
            lastPress = drafts.count - 1
        }
        func appendWait(_ seconds: Double) {
            drafts.append(Draft(kind: .wait, delay: 0, length: seconds, cleanCount: cleanCount()))
            lastPress = nil
        }

        for action in raw {
            switch action {
            case .notice:
                appendWait(base * generator.uniform(in: timing.noticePause))

            case .backspace:
                if deletesLeft > 0 {
                    deletesLeft -= 1
                } else {
                    onScreen -= 1
                    correctCount = min(correctCount, onScreen)
                }
                let interval = keyInterval * timing.backspaceFactor
                    * generator.logNormal(sigma: speed.variability)
                let hold = medianHold * 0.8 * generator.logNormal(sigma: timing.holdVariability)
                appendPress(.backspace, interval: interval, hold: hold)
                previous = nil
                gapOrigin = nil

            case .key(let character, let targetIndex):
                let word = words.span(at: targetIndex)
                var factor = difficulty(of: character, after: previous)
                if let word, word.isCommon, character.isLetter {
                    factor *= timing.commonWordFactor
                }
                var interval = keyInterval * factor * generator.logNormal(sigma: speed.variability)

                // Pauses fall before the first key after a gap, where a typist gathers the next phrase.
                if !character.isWhitespace, let before = previous, before.isWhitespace {
                    if before.isNewline {
                        interval += base * generator.uniform(in: timing.newlinePause)
                    } else if let origin = gapOrigin {
                        if Self.sentenceEnders.contains(origin) {
                            interval += base * generator.uniform(in: timing.sentencePause)
                        } else if Self.clauseBreaks.contains(origin) {
                            interval += base * generator.uniform(in: timing.clausePause)
                        }
                    }
                }
                if let word, word.start == targetIndex, character.isLetter, !drafts.isEmpty {
                    if word.length >= timing.longWordLength {
                        interval += base * generator.uniform(in: timing.longWordPause)
                    }
                    if generator.chance(timing.thinkingPauseRate) {
                        appendWait(base * generator.uniform(in: timing.thinkingPause))
                    }
                }

                if onScreen == correctCount, correctCount < target.count, target[correctCount] == character {
                    correctCount += 1
                }
                onScreen += 1

                let hold = medianHold * generator.logNormal(sigma: timing.holdVariability)
                appendPress(.key(character), interval: interval, hold: hold)

                if character.isWhitespace {
                    if let before = previous, !before.isWhitespace { gapOrigin = before }
                } else {
                    gapOrigin = nil
                }
                previous = character
            }
        }
        return drafts
    }

    private static let sentenceEnders: Set<Character> = [".", "!", "?", "\u{2026}"]
    private static let clauseBreaks: Set<Character> = [",", ";", ":", "\u{2014}", "\u{2013}"]

    /// How much slower or faster than average a key is, given the key before it.
    private func difficulty(of character: Character, after previous: Character?) -> Double {
        let timing = configuration.timing
        guard let placement = geometry.placement(of: character) else {
            return character.isNewline ? 1 : timing.unmappedFactor
        }
        let key = placement.key
        var factor = 1.0

        if key == .space {
            factor = timing.spaceFactor
        } else if let previous, let before = geometry.placement(of: previous)?.key,
                  let hand = key.hand, let previousHand = before.hand {
            if before == key {
                factor = timing.sameKeyFactor
            } else if hand != previousHand {
                factor = timing.alternatingHandFactor
            } else if key.finger == before.finger {
                factor = timing.sameFingerFactor
            } else if abs(key.row - before.row) >= 2 {
                factor = timing.sameHandRowJumpFactor
            } else {
                factor = timing.sameHandFactor
            }
        }

        if placement.modifiers.contains(.shift) { factor *= timing.shiftFactor }
        if placement.modifiers.contains(.option) { factor *= timing.optionFactor }
        if character.isNumber {
            factor *= timing.digitFactor
        } else if !character.isLetter, !character.isWhitespace {
            factor *= timing.symbolFactor
        }
        return factor
    }

    /// Stretches delays so no key goes down sooner than `minimumInterval` after the previous one.
    private static func enforce(minimumInterval: Double, on drafts: inout [Draft]) {
        guard minimumInterval > 0 else { return }
        var sincePreviousDown: Double?
        for index in drafts.indices {
            if drafts[index].isPress {
                if let elapsed = sincePreviousDown, elapsed + drafts[index].delay < minimumInterval {
                    drafts[index].delay = minimumInterval - elapsed
                }
                sincePreviousDown = drafts[index].length
            } else if let elapsed = sincePreviousDown {
                sincePreviousDown = elapsed + drafts[index].delay + drafts[index].length
            }
        }
    }

    /// Keeps as much of the plan as fits in `cap` and hands the rest over for immediate insertion.
    ///
    /// The plan is only ever cut where the screen shows a correct beginning of the target, so
    /// a typo is never left behind. Initial deletions are always kept: there is no other way
    /// to remove text.
    private static func cut(
        _ drafts: [Draft], at cap: Duration, target: [Character], deleteCount: Int
    ) -> TypingPlan {
        let steps = drafts.map(\.step)
        // The initial deletions are one notice pause followed by the backspaces.
        let mandatory = deleteCount > 0 ? deleteCount + 1 : 0
        var elapsed = Duration.zero
        var lastFit: (count: Int, clean: Int)?
        var fits = true
        for (index, step) in steps.enumerated() {
            elapsed += step.duration
            if elapsed > cap, index >= mandatory {
                fits = false
                break
            }
            if let clean = drafts[index].cleanCount {
                lastFit = (index + 1, clean)
            }
        }
        if fits { return TypingPlan(steps: steps) }
        guard let lastFit else {
            return TypingPlan(steps: [], immediateTail: String(target))
        }
        return TypingPlan(
            steps: Array(steps.prefix(lastFit.count)),
            immediateTail: String(target[lastFit.clean...])
        )
    }
}
