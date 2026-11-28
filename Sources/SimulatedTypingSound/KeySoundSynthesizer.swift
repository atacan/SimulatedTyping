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

/// The ingredients of one key sound: a short burst of filtered noise for the impact, a few
/// decaying sine tones for the body, and a quieter second transient for the key's release.
struct KeySoundRecipe: Sendable {
    struct Tone: Sendable {
        var frequency: Double
        /// Time constant of the exponential decay, in seconds.
        var decay: Double
        var gain: Double
    }

    var noiseGain: Double
    var noiseDecay: Double
    /// The noise is band-limited between these frequencies, in hertz.
    var noiseBand: ClosedRange<Double>
    var tones: [Tone]
    /// Tones that ring only on the press, not the release (the typewriter's bell).
    var pressOnlyTones: [Tone] = []
    var releaseDelay: Double
    var releaseGain: Double
    var duration: Double
    /// Peak amplitude in `0...1`.
    var level: Double

    init(preset: KeySoundPreset, kind: KeySoundKind) {
        switch preset {
        case .softLaptop:
            self.init(
                noiseGain: 1.0, noiseDecay: 0.004, noiseBand: 700...5000,
                tones: [Tone(frequency: 210, decay: 0.012, gain: 0.5), Tone(frequency: 470, decay: 0.008, gain: 0.25)],
                releaseDelay: 0.070, releaseGain: 0.35, duration: 0.14, level: 0.35
            )
        case .mechanical:
            self.init(
                noiseGain: 0.9, noiseDecay: 0.006, noiseBand: 1500...9000,
                tones: [
                    Tone(frequency: 150, decay: 0.030, gain: 0.60),
                    Tone(frequency: 1250, decay: 0.012, gain: 0.35),
                    Tone(frequency: 3100, decay: 0.008, gain: 0.20),
                ],
                releaseDelay: 0.085, releaseGain: 0.55, duration: 0.19, level: 0.6
            )
        case .typewriter:
            self.init(
                noiseGain: 1.0, noiseDecay: 0.012, noiseBand: 500...7000,
                tones: [
                    Tone(frequency: 95, decay: 0.040, gain: 0.70),
                    Tone(frequency: 820, decay: 0.030, gain: 0.40),
                    Tone(frequency: 2450, decay: 0.045, gain: 0.30),
                    Tone(frequency: 5200, decay: 0.030, gain: 0.15),
                ],
                releaseDelay: 0.110, releaseGain: 0.30, duration: 0.26, level: 0.8
            )
        }

        // Bigger keys sound lower and longer; backspace is a touch sharper.
        switch kind {
        case .letter:
            break
        case .space:
            scale(pitch: 0.72, decay: 1.3, level: 1.1)
        case .returnKey:
            scale(pitch: 0.80, decay: 1.4, level: 1.15)
            if preset == .typewriter {
                pressOnlyTones = [
                    Tone(frequency: 2093, decay: 0.35, gain: 0.45),
                    Tone(frequency: 4228, decay: 0.20, gain: 0.12),
                ]
                duration = 1.1
            }
        case .backspace:
            scale(pitch: 1.12, decay: 0.9, level: 0.9)
        case .modifier:
            scale(pitch: 0.90, decay: 1.0, level: 0.6)
        }
    }

    private init(
        noiseGain: Double, noiseDecay: Double, noiseBand: ClosedRange<Double>, tones: [Tone],
        releaseDelay: Double, releaseGain: Double, duration: Double, level: Double
    ) {
        self.noiseGain = noiseGain
        self.noiseDecay = noiseDecay
        self.noiseBand = noiseBand
        self.tones = tones
        self.releaseDelay = releaseDelay
        self.releaseGain = releaseGain
        self.duration = duration
        self.level = level
    }

    private mutating func scale(pitch: Double, decay: Double, level: Double) {
        for index in tones.indices {
            tones[index].frequency *= pitch
            tones[index].decay *= decay
        }
        noiseBand = (noiseBand.lowerBound * pitch)...(noiseBand.upperBound * pitch)
        noiseDecay *= decay
        duration *= max(1, decay)
        self.level = min(1, self.level * level)
    }

    /// Renders one variant of the sound as mono samples in `-1...1`.
    ///
    /// Each call draws slightly different pitch, level and noise from the generator, so a
    /// handful of variants keeps repeated keys from sounding identical.
    func render<G: RandomNumberGenerator>(sampleRate: Double, using generator: inout G) -> [Float] {
        let count = Int(duration * sampleRate)
        var samples = [Double](repeating: 0, count: count)

        let pitch = Double.random(in: 0.95...1.05, using: &generator)
        strike(into: &samples, at: 0, gain: 1, pitch: pitch, tones: tones + pressOnlyTones,
               sampleRate: sampleRate, using: &generator)
        let releaseAt = releaseDelay * Double.random(in: 0.9...1.1, using: &generator)
        strike(into: &samples, at: Int(releaseAt * sampleRate), gain: releaseGain, pitch: pitch * 1.15,
               tones: tones, sampleRate: sampleRate, using: &generator)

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
        into samples: inout [Double], at start: Int, gain: Double, pitch: Double, tones: [Tone],
        sampleRate: Double, using generator: inout G
    ) {
        guard start < samples.count else { return }
        // Two one-pole low-pass filters; their difference is a gentle band-pass.
        let upper = 1 - exp(-2 * .pi * min(noiseBand.upperBound * pitch, sampleRate * 0.45) / sampleRate)
        let lower = 1 - exp(-2 * .pi * noiseBand.lowerBound * pitch / sampleRate)
        var upperState = 0.0
        var lowerState = 0.0
        let phases = tones.map { _ in Double.random(in: 0..<(2 * .pi), using: &generator) }
        let attack = 0.0004

        for index in start..<samples.count {
            let time = Double(index - start) / sampleRate
            let white = Double.random(in: -1...1, using: &generator)
            upperState += upper * (white - upperState)
            lowerState += lower * (upperState - lowerState)
            var value = noiseGain * (upperState - lowerState) * 3 * exp(-time / noiseDecay)
            for (tone, phase) in zip(tones, phases) {
                value += tone.gain * sin(2 * .pi * tone.frequency * pitch * time + phase) * exp(-time / tone.decay)
            }
            samples[index] += value * gain * min(1, time / attack)
        }
    }
}
