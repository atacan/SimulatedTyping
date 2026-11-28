/// Locates the words in a run of characters, so the planner can treat letters in context.
struct WordMap {
    struct Span {
        var start: Int
        var end: Int  // exclusive
        var isCommon = false
        var length: Int { end - start }
    }

    private var spans: [Span] = []
    /// The words in order, lowercase, with typographic apostrophes made plain.
    private(set) var words: [String] = []
    private var spanIndex: [Int?]

    init(_ characters: [Character]) {
        spanIndex = Array(repeating: nil, count: characters.count)
        var index = 0
        while index < characters.count {
            guard characters[index].isLetter else {
                index += 1
                continue
            }
            var end = index + 1
            while end < characters.count {
                if characters[end].isLetter {
                    end += 1
                } else if Self.apostrophes.contains(characters[end]), end + 1 < characters.count,
                          characters[end + 1].isLetter {
                    end += 2
                } else {
                    break
                }
            }
            for position in index..<end { spanIndex[position] = spans.count }
            spans.append(Span(start: index, end: end))
            words.append(Self.normalized(characters[index..<end]))
            index = end
        }
    }

    func span(at index: Int) -> Span? {
        guard spanIndex.indices.contains(index), let span = spanIndex[index] else { return nil }
        return spans[span]
    }

    /// Marks the words a language treats as practiced.
    mutating func markCommon(_ commonWords: Set<String>) {
        for index in spans.indices {
            spans[index].isCommon = commonWords.contains(words[index])
        }
    }

    static let apostrophes: Set<Character> = ["'", "\u{2019}"]

    /// The form of a word used for lookups: lowercase, with a plain apostrophe.
    static func normalized<Word: Collection>(_ word: Word) -> String where Word.Element == Character {
        String(word.map { $0 == "\u{2019}" ? "'" : $0 }).lowercased()
    }
}
