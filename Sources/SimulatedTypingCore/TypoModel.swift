/// An action before timing is assigned.
enum RawAction: Equatable {
    /// A key press. `targetIndex` is the position in the target text this press relates to,
    /// which gives the timing pass its word context even when the key itself is a mistake.
    case key(Character, targetIndex: Int)
    case backspace
    /// The moment of noticing a mistake.
    case notice
}

/// Decides which keys are actually pressed to produce a text, slips and corrections included.
///
/// Whatever happens along the way, replaying the result always yields exactly the target:
/// after every slip the model backspaces to the longest correct prefix and carries on from there.
struct TypoModel {
    var errorRate: Double
    var parameters: TypoParameters
    var geometry: any KeyGeometry

    private enum Slip: CaseIterable {
        case substitution, transposition, doubledLetter, droppedLetter
    }

    func actions<G: RandomNumberGenerator>(
        for target: [Character], words: WordMap, using generator: inout G
    ) -> [RawAction] {
        guard errorRate > 0 else {
            return target.indices.map { .key(target[$0], targetIndex: $0) }
        }

        var actions: [RawAction] = []
        // What is on screen. At the top of the loop this is always a prefix of the target.
        var buffer: [Character] = []
        // Positions below this are typed without slips, so a correction always makes progress.
        var protectedUntil = 0

        func press(_ character: Character, at index: Int) {
            actions.append(.key(character, targetIndex: min(index, target.count - 1)))
            buffer.append(character)
        }
        func pressTarget(_ range: Range<Int>) {
            for index in range { press(target[index], at: index) }
        }
        func correct(protecting end: Int) {
            let correct = commonPrefixCount(buffer, target)
            let excess = buffer.count - correct
            if excess > 0 {
                actions.append(.notice)
                actions.append(contentsOf: repeatElement(.backspace, count: excess))
                buffer.removeLast(excess)
            }
            protectedUntil = max(protectedUntil, end)
        }

        while buffer.count < target.count {
            let index = buffer.count
            let character = target[index]
            guard index >= protectedUntil, character.isLetter, let word = words.span(at: index) else {
                press(character, at: index)
                continue
            }

            // A whole-word misspelling, noticed at the end of the word.
            if index == word.start,
               let wrong = misspelling(of: target[word.start..<word.end]),
               generator.chance(min(0.5, errorRate * Double(word.length))) {
                for (offset, wrongCharacter) in wrong.enumerated() {
                    press(wrongCharacter, at: min(word.start + offset, word.end - 1))
                }
                correct(protecting: word.end)
                continue
            }

            guard generator.chance(errorRate) else {
                press(character, at: index)
                continue
            }

            // Letters left in the word after this one. Corrections never wait past the word's end.
            let remaining = word.end - index - 1
            let neighbors = geometry.neighbors(of: character)
            let weights = Slip.allCases.map { slip -> Double in
                switch slip {
                case .substitution: neighbors.isEmpty ? 0 : parameters.substitutionWeight
                case .transposition:
                    remaining >= 1 && target[index + 1] != character ? parameters.transpositionWeight : 0
                case .doubledLetter: parameters.doubledLetterWeight
                case .droppedLetter: remaining >= 1 ? parameters.droppedLetterWeight : 0
                }
            }
            let slip = generator.weightedIndex(weights).map { Slip.allCases[$0] } ?? .doubledLetter

            switch slip {
            case .substitution:
                press(generator.element(of: neighbors) ?? character, at: index)
                let further = generator.integer(in: 0...min(3, remaining))
                pressTarget(index + 1..<index + 1 + further)
                correct(protecting: index + 1 + further)
            case .transposition:
                press(target[index + 1], at: index)
                press(character, at: index + 1)
                let further = generator.integer(in: 0...min(2, remaining - 1))
                pressTarget(index + 2..<index + 2 + further)
                correct(protecting: index + 2 + further)
            case .doubledLetter:
                press(character, at: index)
                press(character, at: index)
                let further = generator.integer(in: 0...min(3, remaining))
                pressTarget(index + 1..<index + 1 + further)
                correct(protecting: index + 1 + further)
            case .droppedLetter:
                let further = generator.integer(in: 1...min(3, remaining))
                pressTarget(index + 1..<index + 1 + further)
                correct(protecting: index + 1 + further)
            }
        }
        return actions
    }

    /// The usual wrong spelling of a word, in the same letter case, if the word is on the list.
    private func misspelling(of word: ArraySlice<Character>) -> [Character]? {
        guard !parameters.misspellings.isEmpty,
              let wrong = parameters.misspellings[String(word).lowercased()], let first = word.first
        else { return nil }
        if word.count > 1, word.allSatisfy(\.isUppercase) {
            return Array(wrong.uppercased())
        }
        if first.isUppercase {
            return Array(wrong.prefix(1).uppercased() + wrong.dropFirst())
        }
        return Array(wrong)
    }
}

/// Number of leading elements the two collections share.
func commonPrefixCount<A: Collection, B: Collection>(_ a: A, _ b: B) -> Int
where A.Element == Character, B.Element == Character {
    var count = 0
    for (x, y) in zip(a, b) {
        guard x == y else { break }
        count += 1
    }
    return count
}
