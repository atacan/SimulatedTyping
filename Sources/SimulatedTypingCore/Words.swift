/// Locates the words in a run of characters, so the planner can treat letters in context.
struct WordMap {
    struct Span {
        var start: Int
        var end: Int  // exclusive
        var isCommon: Bool
        var length: Int { end - start }
    }

    private var spans: [Span] = []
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
            let word = String(characters[index..<end]).lowercased()
            let span = Span(start: index, end: end, isCommon: Self.commonWords.contains(word))
            for position in index..<end { spanIndex[position] = spans.count }
            spans.append(span)
            index = end
        }
    }

    func span(at index: Int) -> Span? {
        guard spanIndex.indices.contains(index), let span = spanIndex[index] else { return nil }
        return spans[span]
    }

    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]

    /// Very common short English words, typed as a single practiced motion.
    static let commonWords: Set<String> = [
        "a", "i", "the", "and", "of", "to", "in", "is", "it", "that", "for", "you", "on", "with",
        "as", "at", "be", "this", "have", "from", "or", "by", "not", "but", "are", "was", "we",
        "can", "an", "your", "all", "will", "if", "do", "my", "so", "me", "no", "up", "he", "she",
        "they", "had", "has", "one", "what", "out", "its", "there", "then", "them", "his", "her",
    ]
}

extension TypoParameters {
    /// A short list of words people commonly misspell, mapped to the usual wrong spelling.
    public static let commonEnglishMisspellings: [String: String] = [
        "the": "teh", "and": "adn", "which": "wich", "their": "thier", "because": "becuase",
        "receive": "recieve", "received": "recieved", "believe": "beleive", "achieve": "acheive",
        "definitely": "definately", "separate": "seperate", "occurred": "occured",
        "until": "untill", "tomorrow": "tommorow", "necessary": "neccessary",
        "government": "goverment", "beginning": "begining", "really": "realy", "weird": "wierd",
        "friend": "freind", "different": "diffrent", "address": "adress", "calendar": "calender",
        "environment": "enviroment", "immediately": "immediatly", "experience": "experiance",
        "business": "buisness", "surprise": "suprise", "truly": "truely", "already": "allready",
        "across": "accross", "apparently": "apparantly", "argument": "arguement",
        "basically": "basicly", "colleague": "collegue", "completely": "completly",
        "disappear": "dissapear", "embarrass": "embarass", "familiar": "familar",
        "finally": "finaly", "foreign": "foriegn", "forty": "fourty", "forward": "foward",
        "grammar": "grammer", "happened": "happend", "interrupt": "interupt",
        "knowledge": "knowlege", "occasion": "ocassion", "piece": "peice",
        "possession": "posession", "preferred": "prefered", "remember": "rember",
        "successful": "succesful", "tongue": "tounge", "unfortunately": "unfortunatly",
        "usually": "usualy", "writing": "writting", "probably": "probly",
    ]
}
