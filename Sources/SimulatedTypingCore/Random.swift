import Foundation

/// A small, fast, seedable generator (SplitMix64).
///
/// Every random decision in a typing plan is drawn from a generator like this one, so the
/// same text, configuration and seed always produce the same plan.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    /// A generator seeded from the system's entropy source.
    public static func randomlySeeded() -> SeededGenerator {
        SeededGenerator(seed: UInt64.random(in: .min ... .max))
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension RandomNumberGenerator {
    /// A uniform value in `0..<1`.
    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    mutating func chance(_ probability: Double) -> Bool {
        unit() < probability
    }

    mutating func uniform(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * unit()
    }

    /// A uniform integer in the closed range.
    mutating func integer(in range: ClosedRange<Int>) -> Int {
        let span = range.upperBound - range.lowerBound + 1
        return range.lowerBound + min(span - 1, Int(unit() * Double(span)))
    }

    /// A standard normal value (Box–Muller).
    mutating func gaussian() -> Double {
        let u1 = max(unit(), .leastNonzeroMagnitude)
        let u2 = unit()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }

    /// A log-normal value with median 1. Right-skewed, like human inter-key intervals.
    mutating func logNormal(sigma: Double) -> Double {
        guard sigma > 0 else { return 1 }
        return exp(sigma * gaussian())
    }

    mutating func element<C: RandomAccessCollection>(of collection: C) -> C.Element? {
        guard !collection.isEmpty else { return nil }
        let offset = integer(in: 0...(collection.count - 1))
        return collection[collection.index(collection.startIndex, offsetBy: offset)]
    }

    /// Picks an index with probability proportional to its weight. Returns `nil` if all weights are zero.
    mutating func weightedIndex(_ weights: [Double]) -> Int? {
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        var roll = unit() * total
        for (index, weight) in weights.enumerated() where weight > 0 {
            roll -= weight
            if roll < 0 { return index }
        }
        return weights.lastIndex { $0 > 0 }
    }
}

extension Duration {
    /// The duration as fractional seconds.
    var inSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
    }
}
