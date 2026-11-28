import Foundation
import SimulatedTypingCore

/// The built-in key sounds. All are synthesized in code; no audio files are involved.
public enum KeySoundPreset: String, Sendable, CaseIterable {
    /// A quiet, low-travel laptop keyboard.
    case softLaptop
    /// A mechanical keyboard with a clear click and a deeper bottom-out.
    case mechanical
    /// A manual typewriter, with a bell on return.
    case typewriter
}

extension KeySoundPreset {
    /// Renders one key sound as mono samples in `-1...1`, for playing or mixing outside
    /// ``SynthesizedKeySoundPlayer``, for example when rendering audio offline.
    ///
    /// Each call draws a slightly different variation from the generator.
    public func samples<G: RandomNumberGenerator>(
        for kind: KeySoundKind, sampleRate: Double = 44_100, using generator: inout G
    ) -> [Float] {
        KeySoundRecipe(preset: self, kind: kind).render(sampleRate: sampleRate, using: &generator)
    }
}

/// The ingredients of one key sound: a sequence of small impacts ("hits"), such as a switch
/// bottoming out and, a little later, the key coming back up.
///
/// Each hit is a short burst of filtered noise plus the ringing it sets off. The ringing is
/// either pure decaying sines (`tones`) or resonances excited by the impact itself (`modes`).
/// Modes vary in pitch and strength from one rendering to the next, which is what keeps
/// plastic and metal from sounding like a beep.
struct KeySoundRecipe: Sendable {
    struct Tone: Sendable {
        var frequency: Double
        /// Time constant of the exponential decay, in seconds.
        var decay: Double
        var gain: Double

        init(_ frequency: Double, decay: Double, gain: Double) {
            self.frequency = frequency
            self.decay = decay
            self.gain = gain
        }
    }

    struct Hit: Sendable {
        /// Seconds after the key goes down.
        var delay: Double = 0
        var gain: Double = 1
        /// Multiplies every frequency of the hit.
        var pitch: Double = 1
        var noiseGain: Double = 1
        var noiseDecay: Double
        /// The noise is band-limited between these frequencies, in hertz.
        var noiseBand: ClosedRange<Double>
        /// Pure decaying sines, identical in every rendering apart from the overall pitch.
        var tones: [Tone] = []
        /// Resonances rung by the impact; each rendering detunes and reweights them a little.
        var modes: [Tone] = []
    }

    var hits: [Hit]
    var duration: Double
    /// Peak amplitude in `0...1`.
    var level: Double

    init(preset: KeySoundPreset, kind: KeySoundKind) {
        switch preset {
        case .softLaptop:
            self = .softLaptop
            adjustForKey(kind)
        case .mechanical:
            self = .mechanical
            adjustForKey(kind)
            if kind == .space || kind == .returnKey {
                // The stabilizer wire of a wide key rattles just after the bottom-out.
                hits.append(Hit(
                    delay: 0.024, gain: 0.30, noiseDecay: 0.003, noiseBand: 1500...6000,
                    modes: [Tone(2300, decay: 0.006, gain: 0.30), Tone(3900, decay: 0.004, gain: 0.20)]
                ))
            }
        case .typewriter:
            self = .typewriter(kind)
        }
    }

    private init(hits: [Hit], duration: Double, level: Double) {
        self.hits = hits
        self.duration = duration
        self.level = level
    }

    // MARK: Presets

    private static let softLaptop: KeySoundRecipe = {
        let tones = [Tone(210, decay: 0.012, gain: 0.5), Tone(470, decay: 0.008, gain: 0.25)]
        return KeySoundRecipe(
            hits: [
                Hit(noiseDecay: 0.004, noiseBand: 700...5000, tones: tones),
                Hit(delay: 0.070, gain: 0.35, pitch: 1.15, noiseDecay: 0.004, noiseBand: 700...5000, tones: tones),
            ],
            duration: 0.14, level: 0.35
        )
    }()

    /// A tactile switch (in the manner of an MX Brown) with plastic keycaps in a plastic case.
    ///
    /// Going down: the stem scrapes over the tactile bump, the keycap bottoms out with a full
    /// low "tock" from the case and bounces once. Coming up: a short scrape, then a brighter
    /// clack as the stem tops out. The many small, slightly mistimed parts are the texture.
    private static let mechanical: KeySoundRecipe = {
        /// A grain of plastic scraping on plastic.
        func scrape(at delay: Double, gain: Double) -> Hit {
            Hit(delay: delay, gain: gain, noiseDecay: 0.0025, noiseBand: 1200...6000,
                modes: [Tone(3100, decay: 0.002, gain: 0.25)])
        }
        return KeySoundRecipe(
            hits: [
                // Tactile bump.
                Hit(gain: 0.30, noiseDecay: 0.0015, noiseBand: 1500...7000,
                    modes: [Tone(3800, decay: 0.003, gain: 0.30)]),
                scrape(at: 0.003, gain: 0.12),
                scrape(at: 0.0065, gain: 0.14),
                // Bottom-out: the keycap and plate...
                Hit(delay: 0.010, noiseDecay: 0.007, noiseBand: 250...5000,
                    modes: [
                        Tone(240, decay: 0.010, gain: 0.50),
                        Tone(410, decay: 0.007, gain: 0.40),
                        Tone(780, decay: 0.005, gain: 0.30),
                        Tone(1300, decay: 0.004, gain: 0.25),
                        Tone(2100, decay: 0.003, gain: 0.18),
                        Tone(3400, decay: 0.003, gain: 0.10),
                        Tone(5600, decay: 0.020, gain: 0.03),   // spring ping
                    ]),
                // ...the hollow case under them...
                Hit(delay: 0.010, gain: 0.75, noiseDecay: 0.014, noiseBand: 100...600,
                    modes: [Tone(150, decay: 0.010, gain: 0.30)]),
                // ...and one small bounce.
                Hit(delay: 0.0145, gain: 0.28, noiseDecay: 0.003, noiseBand: 800...5000),
                // Release.
                scrape(at: 0.088, gain: 0.10),
                Hit(delay: 0.095, gain: 0.50, noiseDecay: 0.005, noiseBand: 500...7000,
                    modes: [
                        Tone(520, decay: 0.006, gain: 0.30),
                        Tone(1100, decay: 0.004, gain: 0.30),
                        Tone(2000, decay: 0.003, gain: 0.28),
                        Tone(3200, decay: 0.003, gain: 0.22),
                        Tone(4800, decay: 0.003, gain: 0.15),
                    ]),
                Hit(delay: 0.095, gain: 0.25, noiseDecay: 0.010, noiseBand: 150...800),
            ],
            duration: 0.22, level: 0.6
        )
    }()

    /// A manual typewriter. Unlike a keyboard, its keys do different things, so each kind of
    /// key has its own sound rather than a retuned letter.
    private static func typewriter(_ kind: KeySoundKind) -> KeySoundRecipe {
        /// The carriage escapement letting go of one tooth.
        func tick(at delay: Double, gain: Double) -> Hit {
            Hit(delay: delay, gain: gain, noiseDecay: 0.002, noiseBand: 2000...7000,
                modes: [Tone(2800, decay: 0.006, gain: 0.30), Tone(4300, decay: 0.005, gain: 0.20)])
        }
        /// Something heavy and dull coming to rest: a typebar, the space bar, the carriage.
        func clunk(at delay: Double, gain: Double, pitch: Double = 1) -> Hit {
            // Low resonances are damped almost at once: left to ring, they sound like wood.
            Hit(delay: delay, gain: gain, pitch: pitch, noiseDecay: 0.012, noiseBand: 150...1400,
                modes: [Tone(190, decay: 0.008, gain: 0.30), Tone(470, decay: 0.004, gain: 0.18)])
        }

        switch kind {
        case .letter:
            // The type slug cracks against the paper and platen, the frame rings briefly,
            // the carriage steps on, and the typebar drops back into the basket.
            return KeySoundRecipe(
                hits: [
                    // The crack itself is nearly all noise; only thin metal rings, high and faint.
                    Hit(noiseDecay: 0.0035, noiseBand: 1800...10000,
                        modes: [
                            Tone(2700, decay: 0.012, gain: 0.10),
                            Tone(3450, decay: 0.016, gain: 0.09),
                            Tone(4300, decay: 0.012, gain: 0.08),
                            Tone(5600, decay: 0.010, gain: 0.07),
                            Tone(6900, decay: 0.008, gain: 0.05),
                            Tone(8300, decay: 0.006, gain: 0.04),
                        ]),
                    // The rubber platen: a dull thump with no pitch.
                    Hit(gain: 0.8, noiseDecay: 0.014, noiseBand: 90...500,
                        modes: [Tone(120, decay: 0.012, gain: 0.30)]),
                    Hit(gain: 0.5, noiseDecay: 0.007, noiseBand: 500...2500),
                    tick(at: 0.022, gain: 0.35),
                    clunk(at: 0.085, gain: 0.22, pitch: 1.3),
                ],
                duration: 0.30, level: 0.8
            )
        case .space:
            // No typebar: only the space bar's thump and the carriage stepping on.
            return KeySoundRecipe(
                hits: [clunk(at: 0, gain: 1), tick(at: 0.014, gain: 0.40)],
                duration: 0.22, level: 0.6
            )
        case .backspace:
            // The carriage is pushed back one tooth.
            return KeySoundRecipe(
                hits: [tick(at: 0, gain: 0.6), clunk(at: 0.016, gain: 1, pitch: 1.2), tick(at: 0.060, gain: 0.4)],
                duration: 0.24, level: 0.65
            )
        case .modifier:
            // The shift key lifts the whole type basket.
            return KeySoundRecipe(hits: [clunk(at: 0, gain: 1, pitch: 0.85)], duration: 0.22, level: 0.45)
        case .returnKey:
            // The bell, then the carriage is pulled back along its ratchet and hits the stop.
            var hits = [
                Hit(gain: 0.55, noiseGain: 0.15, noiseDecay: 0.002, noiseBand: 2000...8000,
                    tones: [
                        Tone(2350, decay: 0.32, gain: 0.60),
                        Tone(5480, decay: 0.16, gain: 0.16),
                        Tone(8900, decay: 0.07, gain: 0.06),
                    ]),
                clunk(at: 0.030, gain: 0.5),
            ]
            let teeth = 22
            for tooth in 0..<teeth {
                let progress = Double(tooth) / Double(teeth - 1)
                hits.append(tick(at: 0.070 + 0.300 * progress, gain: 0.16 + 0.12 * progress))
            }
            hits.append(clunk(at: 0.400, gain: 0.9, pitch: 0.9))
            return KeySoundRecipe(hits: hits, duration: 1.2, level: 0.8)
        }
    }

    /// Retunes a letter key into another key of the same keyboard: bigger keys sound lower
    /// and longer; backspace is a touch sharper.
    private mutating func adjustForKey(_ kind: KeySoundKind) {
        switch kind {
        case .letter: break
        case .space: scale(pitch: 0.72, decay: 1.3, level: 1.1)
        case .returnKey: scale(pitch: 0.80, decay: 1.4, level: 1.15)
        case .backspace: scale(pitch: 1.12, decay: 0.9, level: 0.9)
        case .modifier: scale(pitch: 0.90, decay: 1.0, level: 0.6)
        }
    }

    private mutating func scale(pitch: Double, decay: Double, level: Double) {
        for index in hits.indices {
            hits[index].pitch *= pitch
            hits[index].noiseDecay *= decay
            for tone in hits[index].tones.indices { hits[index].tones[tone].decay *= decay }
            for mode in hits[index].modes.indices { hits[index].modes[mode].decay *= decay }
        }
        duration *= max(1, decay)
        self.level = min(1, self.level * level)
    }

    // MARK: Rendering

    /// Renders one variant of the sound as mono samples in `-1...1`.
    ///
    /// Each call draws slightly different pitch, level, timing and noise from the generator,
    /// so a handful of variants keeps repeated keys from sounding identical.
    func render<G: RandomNumberGenerator>(sampleRate: Double, using generator: inout G) -> [Float] {
        let count = Int(duration * sampleRate)
        var samples = [Double](repeating: 0, count: count)

        let pitch = Double.random(in: 0.95...1.05, using: &generator)
        for hit in hits {
            strike(hit, into: &samples, pitch: pitch, sampleRate: sampleRate, using: &generator)
        }

        // Fade the tail so the buffer ends in silence, then set the peak.
        let fade = min(count, Int(0.005 * sampleRate))
        for offset in 0..<fade {
            samples[count - 1 - offset] *= Double(offset) / Double(fade)
        }
        let peak = samples.reduce(0) { max($0, abs($1)) }
        guard peak > 0 else { return samples.map { _ in 0 } }
        let gain = level * Double.random(in: 0.85...1.0, using: &generator) / peak
        return samples.map { Float($0 * gain) }
    }

    private func strike<G: RandomNumberGenerator>(
        _ hit: Hit, into samples: inout [Double], pitch: Double, sampleRate: Double, using generator: inout G
    ) {
        let start = Int(hit.delay * Double.random(in: 0.9...1.1, using: &generator) * sampleRate)
        guard start < samples.count else { return }
        let pitch = pitch * hit.pitch
        // After ten time constants nothing audible is left.
        let longestDecay = (hit.tones + hit.modes).reduce(hit.noiseDecay) { max($0, $1.decay) }
        let count = min(samples.count - start, Int(longestDecay * 10 * sampleRate) + 1)
        var local = [Double](repeating: 0, count: count)

        // Noise through two one-pole low-pass filters; their difference is a gentle band-pass.
        let upper = 1 - exp(-2 * .pi * min(hit.noiseBand.upperBound * pitch, sampleRate * 0.45) / sampleRate)
        let lower = 1 - exp(-2 * .pi * hit.noiseBand.lowerBound * pitch / sampleRate)
        var upperState = 0.0
        var lowerState = 0.0
        let phases = hit.tones.map { _ in Double.random(in: 0..<(2 * .pi), using: &generator) }
        for index in 0..<count {
            let time = Double(index) / sampleRate
            let white = Double.random(in: -1...1, using: &generator)
            upperState += upper * (white - upperState)
            lowerState += lower * (upperState - lowerState)
            var value = hit.noiseGain * (upperState - lowerState) * 3 * exp(-time / hit.noiseDecay)
            for (tone, phase) in zip(hit.tones, phases) {
                value += tone.gain * sin(2 * .pi * tone.frequency * pitch * time + phase) * exp(-time / tone.decay)
            }
            local[index] = value
        }

        // Modes: two-pole resonators, all rung by the same half-millisecond knock.
        if !hit.modes.isEmpty {
            let knock = (0..<min(count, Int(0.003 * sampleRate))).map { index in
                Double.random(in: -1...1, using: &generator) * exp(-Double(index) / (0.0005 * sampleRate))
            }
            var ring = [Double](repeating: 0, count: count)
            for mode in hit.modes {
                let detune = Double.random(in: 0.94...1.06, using: &generator)
                let weight = Double.random(in: 0.8...1.2, using: &generator)
                let frequency = min(mode.frequency * pitch * detune, sampleRate * 0.45)
                let radius = exp(-1 / (mode.decay * sampleRate))
                let feedback1 = 2 * radius * cos(2 * .pi * frequency / sampleRate)
                let feedback2 = -radius * radius
                var previous = 0.0
                var beforePrevious = 0.0
                var peak = 0.0
                for index in 0..<count {
                    let value = feedback1 * previous + feedback2 * beforePrevious + (index < knock.count ? knock[index] : 0)
                    beforePrevious = previous
                    previous = value
                    ring[index] = value
                    peak = max(peak, abs(value))
                }
                guard peak > 0 else { continue }
                let gain = mode.gain * weight / peak
                for index in 0..<count { local[index] += ring[index] * gain }
            }
        }

        let attack = 0.0004 * sampleRate
        for index in 0..<count {
            samples[start + index] += local[index] * hit.gain * min(1, Double(index) / attack)
        }
    }
}
