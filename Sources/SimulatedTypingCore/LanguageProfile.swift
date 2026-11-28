import Foundation

/// What the planner knows about one language: its practiced words and its usual spelling mistakes.
///
/// Slips of the finger need no language data. A profile adds the mistakes that come from
/// the head rather than the hand: a short list of words people get wrong, and rules that
/// produce a plausible wrong spelling for any word, inflected or not.
///
/// The built-in profiles are small on purpose. Extend one, or write your own:
///
/// ```swift
/// var german = LanguageProfile.german
/// german.misspellings["rhythmus"] = "rytmus"
/// configuration.languages = [german]
/// ```
public struct LanguageProfile: Sendable, Equatable {
    /// The language code, such as `"en"` or `"de"`. Informational.
    public var code: String
    /// Very common short words (lowercase), typed as a single practiced motion. They are
    /// typed a little faster, and they are the main evidence for recognising the language.
    public var commonWords: Set<String>
    /// Correct spelling (lowercase) to a common misspelling.
    public var misspellings: [String: String]
    /// Ways to misspell a word that is not on the ``misspellings`` list.
    public var rules: [MisspellingRule]
    /// Lowercase characters that set this language apart from the others it is detected
    /// among, such as `ß` for German.
    public var distinctiveCharacters: Set<Character>

    public init(
        code: String,
        commonWords: Set<String> = [],
        misspellings: [String: String] = [:],
        rules: [MisspellingRule] = [],
        distinctiveCharacters: Set<Character> = []
    ) {
        self.code = code
        self.commonWords = commonWords
        self.misspellings = misspellings
        self.rules = rules
        self.distinctiveCharacters = distinctiveCharacters
    }
}

/// A way of getting a word's spelling wrong that applies to any word with the right letters in it.
public enum MisspellingRule: Sendable, Hashable {
    /// Leaves the accent or other mark off a letter: "café" becomes "cafe".
    case dropDiacritic
    /// Types a doubled letter once: "address" becomes "adress".
    case collapseDoubledLetter
    /// Doubles a consonant between two vowels: "tomorrow" becomes "tommorow".
    case doubleConsonant
    /// Types one spelling in place of another: `.replace("ß", with: "ss")`. Both in lowercase.
    case replace(String, with: String)

    /// How likely one opportunity for this mistake is to be taken, relative to a slip of the finger.
    var weight: Double {
        switch self {
        case .dropDiacritic, .collapseDoubledLetter, .replace: 0.5
        case .doubleConsonant: 0.1
        }
    }
}

// MARK: - Detection

extension LanguageProfile {
    /// The profile that best matches the text, or `nil` if there are no candidates.
    ///
    /// Each common word counts as one piece of evidence and each distinctive character as
    /// two. Without any evidence, and in a tie, the earliest candidate wins.
    public static func detect(_ text: String, among candidates: [LanguageProfile] = builtIn) -> LanguageProfile? {
        let characters = Array(text)
        return best(for: characters, words: WordMap(characters).words, among: candidates)
    }

    static func best(
        for characters: [Character], words: [String], among candidates: [LanguageProfile]
    ) -> LanguageProfile? {
        guard candidates.count > 1 else { return candidates.first }
        var scores = [Int](repeating: 0, count: candidates.count)
        for word in words {
            for (index, candidate) in candidates.enumerated() where candidate.commonWords.contains(word) {
                scores[index] += 1
            }
        }
        for character in characters where !character.isASCII && character.isLetter {
            let lowercase = character.lowercased().first ?? character
            for (index, candidate) in candidates.enumerated()
            where candidate.distinctiveCharacters.contains(lowercase) {
                scores[index] += 2
            }
        }
        let highest = scores.max() ?? 0
        return candidates[scores.firstIndex(of: highest) ?? 0]
    }
}

// MARK: - Misspelling a word

extension LanguageProfile {
    /// The listed wrong spelling of a word, in the word's letter case.
    ///
    /// A word with an apostrophe is also looked up part by part, so "l'adresse" finds "adresse".
    func listedMisspelling(of word: ArraySlice<Character>) -> [Character]? {
        guard !misspellings.isEmpty else { return nil }
        let pieces = word.split(whereSeparator: { WordMap.apostrophes.contains($0) })
        if pieces.count > 1, let wrong = misspellings[WordMap.normalized(word)] {
            return Self.cased(wrong, like: word)
        }
        for piece in pieces {
            guard let wrong = misspellings[String(piece).lowercased()] else { continue }
            return Array(word[word.startIndex..<piece.startIndex]) + Self.cased(wrong, like: piece)
                + Array(word[piece.endIndex...])
        }
        return nil
    }

    /// Every wrong spelling the rules can make of a word, one per place a rule applies.
    func ruleMisspellings(of word: ArraySlice<Character>) -> [(characters: [Character], weight: Double)] {
        let word = Array(word)
        var result: [(characters: [Character], weight: Double)] = []
        for rule in rules {
            for wrong in rule.misspellings(of: word) where wrong != word {
                result.append((wrong, rule.weight))
            }
        }
        return result
    }

    /// Gives lowercase text the capitalisation of the original: all capitals, a leading capital, or neither.
    static func cased<Original: Collection>(_ text: String, like original: Original) -> [Character]
    where Original.Element == Character {
        guard let first = original.first, first.isUppercase else { return Array(text) }
        if original.count > 1, original.allSatisfy({ $0.isUppercase || !$0.isLetter }) {
            return Array(text.uppercased())
        }
        return Array(text.prefix(1).uppercased() + text.dropFirst())
    }
}

extension MisspellingRule {
    func misspellings(of word: [Character]) -> [[Character]] {
        var result: [[Character]] = []
        switch self {
        case .dropDiacritic:
            for index in word.indices {
                guard let plain = word[index].withoutDiacritics else { continue }
                var wrong = word
                wrong[index] = plain
                result.append(wrong)
            }

        case .collapseDoubledLetter:
            for index in word.indices.dropFirst()
            where word[index] == word[index - 1] && word[index].isLetter {
                // One mistake per run of equal letters.
                if index >= 2, word[index - 2] == word[index] { continue }
                var wrong = word
                wrong.remove(at: index)
                result.append(wrong)
            }

        case .doubleConsonant:
            guard word.count >= 3 else { break }
            for index in 1..<word.count - 1
            where word[index].isDoublableConsonant && word[index - 1].isVowel && word[index + 1].isVowel {
                var wrong = word
                wrong.insert(word[index], at: index)
                result.append(wrong)
            }

        case .replace(let pattern, let replacement):
            let length = pattern.count
            guard length > 0, word.count >= length else { break }
            for start in 0...(word.count - length) {
                let segment = word[start..<start + length]
                guard String(segment).lowercased() == pattern else { continue }
                var wrong = word
                wrong.replaceSubrange(start..<start + length, with: LanguageProfile.cased(replacement, like: segment))
                result.append(wrong)
            }
        }
        return result
    }
}

extension Character {
    /// The letter without its accents, for Latin, Greek and Cyrillic letters that carry any.
    var withoutDiacritics: Character? {
        guard !isASCII else { return nil }
        let scalars = String(self).decomposedStringWithCanonicalMapping.unicodeScalars
        guard let base = scalars.first, base.value < 0x530 else { return nil }
        var plain = String.UnicodeScalarView()
        for scalar in scalars where scalar.properties.generalCategory != .nonspacingMark {
            plain.append(scalar)
        }
        guard plain.count < scalars.count, !plain.isEmpty else { return nil }
        let text = String(plain)
        return text.count == 1 ? text.first : nil
    }

    fileprivate var isVowel: Bool {
        guard let plain = (withoutDiacritics ?? self).lowercased().first else { return false }
        return "aeiouyı".contains(plain)
    }

    /// Consonants that are commonly written double, so doubling one looks like an honest mistake.
    fileprivate var isDoublableConsonant: Bool {
        guard let lowercase = lowercased().first else { return false }
        return "bcdfglmnprst".contains(lowercase)
    }
}
