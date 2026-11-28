import SimulatedTypingCore
import Testing

private let samples: [(code: String, text: String)] = [
    ("en", "We received the letters, and until tomorrow nobody will answer them because the office is closed."),
    ("de", "Wir haben die Briefe erhalten, aber bis morgen wird sie wahrscheinlich niemand beantworten, weil das Büro geschlossen ist und die Straße gesperrt bleibt."),
    ("fr", "Nous avons reçu les lettres à l'adresse du café, mais personne ne répondra avant demain parce que le bureau est fermé."),
    ("es", "Hemos recibido las cartas, pero nadie las contestará hasta mañana porque la oficina está cerrada y no hay más información."),
    ("it", "Abbiamo ricevuto le lettere, ma nessuno risponderà fino a domani perché l'ufficio è chiuso e soprattutto non c'è nessuno."),
    ("pt", "Recebemos as cartas, mas ninguém vai responder até amanhã porque o escritório está fechado e não há exceção."),
    ("nl", "We hebben de brieven ontvangen, maar tot morgen zal niemand ze eigenlijk beantwoorden omdat het kantoor gesloten is."),
    ("tr", "Mektupları aldık ama yarına kadar kimse cevap vermeyecek çünkü ofis kapalı ve herkes çok yorgun değil mi?"),
]

/// Every run of letters that was on screen at the moment a correction began.
private func wrongWords(in plan: TypingPlan) -> Set<String> {
    var result: Set<String> = []
    var buffer: [Character] = []
    var previousWasKey = false
    for step in plan.steps {
        switch step.action {
        case .key(let character):
            buffer.append(character)
            previousWasKey = true
        case .backspace:
            if previousWasKey, let start = buffer.lastIndex(where: { !$0.isLetter && $0 != "'" }) {
                result.insert(String(buffer[(start + 1)...]))
            } else if previousWasKey {
                result.insert(String(buffer))
            }
            buffer.removeLast()
            previousWasKey = false
        case .wait: break
        }
    }
    return result
}

private func wrongWords(
    typing text: String, languages: [LanguageProfile] = LanguageProfile.builtIn, seeds: Range<UInt64> = 0..<300
) -> Set<String> {
    var result: Set<String> = []
    let configuration = TypingConfiguration(accuracy: 0.9, languages: languages)
    for seed in seeds {
        result.formUnion(wrongWords(in: makePlan(text, configuration, seed: seed)))
    }
    return result
}

@Suite struct LanguageTests {
    @Test(arguments: samples.map(\.code))
    func detectsTheLanguage(code: String) throws {
        let sample = try #require(samples.first { $0.code == code })
        #expect(LanguageProfile.detect(sample.text)?.code == code)
    }

    @Test func detectionFallsBackToTheFirstCandidate() {
        #expect(LanguageProfile.detect("Zxqv 123")?.code == "en")
        #expect(LanguageProfile.detect("Zxqv 123", among: [.turkish, .german])?.code == "tr")
        #expect(LanguageProfile.detect("anything", among: []) == nil)
    }

    @Test(arguments: LanguageProfile.builtIn.map(\.code))
    func builtInDataIsWellFormed(code: String) throws {
        let profile = try #require(LanguageProfile.builtIn.first { $0.code == code })
        #expect(!profile.commonWords.isEmpty)
        for word in profile.commonWords { #expect(word == word.lowercased()) }
        for (right, wrong) in profile.misspellings {
            #expect(right == right.lowercased(), "\(right)")
            #expect(right != wrong, "\(right)")
            #expect(!right.hasPrefix(wrong), "\(right) would be typed correctly up to its end")
            #expect(right.allSatisfy { $0.isLetter }, "\(right)")
        }
    }

    @Test(arguments: samples.map(\.code), [0.5, 0.9])
    func replayYieldsTheTargetInEveryLanguage(code: String, accuracy: Double) throws {
        let sample = try #require(samples.first { $0.code == code })
        for seed in 0..<60 as Range<UInt64> {
            let plan = makePlan(sample.text, TypingConfiguration(accuracy: accuracy), seed: seed)
            #expect(plan.replay() == sample.text, "seed \(seed)")
        }
    }

    @Test func diacriticsAreDroppedAndPutBack() {
        let wrong = wrongWords(typing: "Le café est fermé, à bientôt.")
        #expect(wrong.contains("cafe"))
        #expect(wrong.contains("ferme"))
    }

    @Test func rulesApplyToWordsThatAreNotListed() {
        let german = wrongWords(typing: "Die Straße ist auf der Karte.", languages: [.german])
        #expect(german.contains { $0.hasPrefix("Strass") })

        let turkish = wrongWords(typing: "Kapının ışığı yanıyor.", languages: [.turkish])
        #expect(turkish.contains { $0.hasPrefix("Kapi") })
        #expect(turkish.contains { $0.hasPrefix("iş") })
        #expect(turkish.contains { $0.hasPrefix("ıs") })

        let english = wrongWords(typing: "A committee of bookkeepers.", languages: [.english])
        #expect(english.contains { $0.hasPrefix("comit") || $0.hasPrefix("commite") })
    }

    @Test func listedMisspellingsFollowTheLanguageAndTheLetterCase() {
        #expect(wrongWords(typing: "Das ist wahrscheinlich der Standard.").contains("Standart"))
        #expect(wrongWords(typing: "Voici l'adresse et le langage.").contains("l'addresse"))
        #expect(wrongWords(typing: "WE RECEIVED THE LETTERS.").contains("RECIEVED"))
        // A fixed language ignores what the text looks like.
        #expect(!wrongWords(typing: "Das ist der Standard.", languages: [.english]).contains("Standart"))
    }

    @Test func noLanguagesLeavesOnlySlips() {
        let wrong = wrongWords(typing: "Le café est fermé.", languages: [])
        #expect(!wrong.contains("cafe"))
        #expect(!wrong.isEmpty)
    }

    @Test func ruleFactorOfZeroTurnsRulesOff() {
        var configuration = TypingConfiguration(accuracy: 0.9, languages: [.german])
        configuration.typos.misspellingRuleFactor = 0
        configuration.typos.substitutionWeight = 0
        configuration.typos.droppedLetterWeight = 0
        configuration.typos.transpositionWeight = 0
        for seed in 0..<200 as Range<UInt64> {
            let wrong = wrongWords(in: makePlan("Die Straße.", configuration, seed: seed))
            #expect(!wrong.contains { $0.hasPrefix("Strass") })
        }
    }

    @Test func commonWordsOfTheLanguageAreTypedFaster() {
        // Same letters and seed; only the profile's common words differ.
        var slow = LanguageProfile.german
        slow.commonWords = []
        func duration(_ profile: LanguageProfile) -> Duration {
            let configuration = TypingConfiguration(speed: .realistic, languages: [profile])
            return makePlan("und und und und und und", configuration, seed: 5).steps
                .reduce(.zero) { $0 + $1.delayBefore }
        }
        #expect(duration(.german) < duration(slow))
    }
}
