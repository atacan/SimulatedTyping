/// How fast to type.
public enum SpeedProfile: Sendable, Equatable {
    /// Several hundred words per minute, still with a human rhythm. Suited to dictation.
    case fast
    /// Roughly the speed of a competent human typist.
    case realistic
    /// - Parameters:
    ///   - wpm: Average words per minute, at five characters per word.
    ///   - variability: Spread of the inter-key intervals (sigma of a log-normal). `0` is
    ///     metronomic, `0.25` is natural, larger values are more erratic.
    case custom(wpm: Double, variability: Double)

    public var wordsPerMinute: Double {
        switch self {
        case .fast: 300
        case .realistic: 60
        case .custom(let wpm, _): max(1, wpm)
        }
    }

    public var variability: Double {
        switch self {
        case .fast: 0.22
        case .realistic: 0.28
        case .custom(_, let variability): max(0, variability)
        }
    }

    /// The average time per character at this speed.
    public var baseInterval: Duration {
        .seconds(60 / (wordsPerMinute * 5))
    }
}

/// The tunable constants of the timing model.
///
/// Factors multiply the inter-key interval. Pauses are ranges in multiples of the base
/// interval, so they shrink and grow with the speed profile.
public struct TimingParameters: Sendable, Equatable {
    /// Scales every keystroke interval so that the long-run average, pauses included, lands
    /// on the profile's words per minute.
    public var calibration = 0.80

    public var sameFingerFactor = 1.45
    public var sameKeyFactor = 0.90
    public var sameHandRowJumpFactor = 1.30
    public var sameHandFactor = 1.05
    public var alternatingHandFactor = 0.88
    public var spaceFactor = 0.90
    public var shiftFactor = 1.35
    public var optionFactor = 1.60
    public var digitFactor = 1.25
    public var symbolFactor = 1.20
    /// For characters with no key on the layout.
    public var unmappedFactor = 1.40
    /// For letters of very common short words, which are typed as a burst.
    public var commonWordFactor = 0.75
    public var backspaceFactor = 0.65

    public var sentencePause: ClosedRange<Double> = 3.5...6.5
    public var clausePause: ClosedRange<Double> = 1.2...2.2
    public var newlinePause: ClosedRange<Double> = 2.5...4.5
    /// Hesitation before a word of at least ``longWordLength`` letters.
    public var longWordPause: ClosedRange<Double> = 0.5...1.2
    public var longWordLength = 8
    /// Chance, per word, of a longer pause for thought.
    public var thinkingPauseRate = 0.03
    public var thinkingPause: ClosedRange<Double> = 5...12
    /// The moment of noticing a mistake, before the backspaces.
    public var noticePause: ClosedRange<Double> = 1.5...3.5

    /// Median key hold time as a fraction of the base interval, clamped to ``holdRange``.
    public var holdFraction = 0.45
    public var holdRange: ClosedRange<Duration> = .milliseconds(12)...(.milliseconds(110))
    public var holdVariability = 0.20

    public init() {}
}

/// The tunable constants of the typo model.
public struct TypoParameters: Sendable, Equatable {
    /// Relative frequency of each kind of slip.
    public var substitutionWeight = 0.45
    public var transpositionWeight = 0.20
    public var doubledLetterWeight = 0.15
    public var droppedLetterWeight = 0.20
    /// Scales how often a language's ``MisspellingRule``s are applied. `0` turns them off.
    public var misspellingRuleFactor = 1.0

    public init() {}
}

/// Everything that shapes a typing plan.
public struct TypingConfiguration: Sendable, Equatable {
    public var speed: SpeedProfile
    /// Probability that a letter is typed correctly at the first attempt, in `0...1`.
    /// `1` disables typos. Every typo is corrected, so the final text is always exact.
    public var accuracy: Double
    /// Upper bound on the time a plan may take. Typing speeds up to fit; anything that still
    /// does not fit is inserted in one go at the end. In streaming use this applies to each
    /// revision separately.
    public var maxDuration: Duration?
    /// Seed for all random decisions. `nil` picks a random seed.
    public var seed: UInt64?
    /// The largest revision, in backspaces, the session will carry out when the target text changes.
    public var maxBackspaces: Int
    public var timing: TimingParameters
    public var typos: TypoParameters
    /// The languages the text may be in. Each text is matched to one of them, which supplies
    /// the practiced words and the spelling mistakes; see ``LanguageProfile/detect(_:among:)``.
    /// Pass a single profile to fix the language, or none to keep to slips of the finger.
    public var languages: [LanguageProfile]

    public init(
        speed: SpeedProfile = .fast,
        accuracy: Double = 1.0,
        maxDuration: Duration? = nil,
        seed: UInt64? = nil,
        maxBackspaces: Int = 80,
        timing: TimingParameters = .init(),
        typos: TypoParameters = .init(),
        languages: [LanguageProfile] = LanguageProfile.builtIn
    ) {
        self.speed = speed
        self.accuracy = accuracy
        self.maxDuration = maxDuration
        self.seed = seed
        self.maxBackspaces = maxBackspaces
        self.timing = timing
        self.typos = typos
        self.languages = languages
    }
}
