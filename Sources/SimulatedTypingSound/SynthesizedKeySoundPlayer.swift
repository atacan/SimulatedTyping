#if os(macOS)
import AVFoundation
import SimulatedTypingCore
import Synchronization

/// Plays synthesized key sounds through `AVAudioEngine`.
///
/// The sounds are rendered once, several variants per kind of key, and played from a small
/// pool of voices so that fast typing overlaps cleanly. The engine starts on the first
/// sound and stops again after a quiet period.
public final class SynthesizedKeySoundPlayer: KeySoundPlayer, @unchecked Sendable {
    private struct Settings {
        var isMuted = false
        var volume: Float
        var preset: KeySoundPreset
    }

    private let settings: Mutex<Settings>
    private let idleTimeout: TimeInterval
    private let variantCount: Int

    // Everything below is touched only on `queue`.
    private let queue = DispatchQueue(label: "SimulatedTyping.KeySoundPlayer", qos: .userInteractive)
    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var buffers: [KeySoundKind: [AVAudioPCMBuffer]] = [:]
    private var idleTimer: DispatchWorkItem?
    /// Separate from any typing generator, so sound never changes a typing plan.
    private var generator: SeededGenerator

    /// - Parameters:
    ///   - preset: Which keyboard to imitate.
    ///   - volume: Linear gain in `0...1`.
    ///   - voiceCount: How many sounds can overlap.
    ///   - variantsPerKind: How many different renderings of each kind of key to rotate through.
    ///   - idleTimeout: Seconds of silence after which the audio engine stops.
    ///   - seed: Seed for the variations between sounds. `nil` picks a random seed.
    public init(
        preset: KeySoundPreset = .softLaptop,
        volume: Float = 0.6,
        voiceCount: Int = 8,
        variantsPerKind: Int = 6,
        idleTimeout: TimeInterval = 3,
        seed: UInt64? = nil
    ) {
        self.settings = Mutex(Settings(volume: volume, preset: preset))
        self.idleTimeout = idleTimeout
        self.variantCount = max(1, variantsPerKind)
        self.generator = seed.map(SeededGenerator.init(seed:)) ?? .randomlySeeded()
        self.format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!

        for _ in 0..<max(1, voiceCount) {
            let voice = AVAudioPlayerNode()
            engine.attach(voice)
            // A voice that cannot be connected is left out; with none, the player stays silent.
            guard (try? engine.connectNode(voice, to: engine.mainMixerNode, format: format)) != nil else {
                engine.detach(voice)
                continue
            }
            voices.append(voice)
        }
        queue.async { self.render(preset) }
    }

    deinit {
        idleTimer?.cancel()
        engine.stop()
    }

    public var isMuted: Bool {
        get { settings.withLock { $0.isMuted } }
        set { settings.withLock { $0.isMuted = newValue } }
    }

    public var volume: Float {
        get { settings.withLock { $0.volume } }
        set { settings.withLock { $0.volume = min(1, max(0, newValue)) } }
    }

    /// The keyboard being imitated. Changing it re-renders the sounds in the background.
    public var preset: KeySoundPreset {
        get { settings.withLock { $0.preset } }
        set {
            settings.withLock { $0.preset = newValue }
            queue.async { self.render(newValue) }
        }
    }

    public func play(_ kind: KeySoundKind) {
        let (isMuted, volume) = settings.withLock { ($0.isMuted, $0.volume) }
        guard !isMuted, volume > 0 else { return }
        queue.async { self.playOnQueue(kind, volume: volume) }
    }

    /// Starts the audio engine ahead of time, so the first key sound is not late.
    public func prepare() {
        guard !isMuted else { return }
        queue.async {
            self.startEngineIfNeeded()
            self.scheduleIdleStop()
        }
    }

    // MARK: On the queue

    private func render(_ preset: KeySoundPreset) {
        var rendered: [KeySoundKind: [AVAudioPCMBuffer]] = [:]
        for kind in KeySoundKind.allCases {
            let recipe = KeySoundRecipe(preset: preset, kind: kind)
            rendered[kind] = (0..<variantCount).compactMap { _ in
                let samples = recipe.render(sampleRate: format.sampleRate, using: &generator)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                      let channel = buffer.floatChannelData?[0]
                else { return nil }
                samples.withUnsafeBufferPointer { source in
                    channel.update(from: source.baseAddress!, count: samples.count)
                }
                buffer.frameLength = AVAudioFrameCount(samples.count)
                return buffer
            }
        }
        buffers = rendered
    }

    private func playOnQueue(_ kind: KeySoundKind, volume: Float) {
        guard !voices.isEmpty, let buffer = buffers[kind]?.randomElement(using: &generator),
              startEngineIfNeeded()
        else { return }
        // Take the voice that has been playing longest; with enough voices it has long finished.
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        voice.volume = volume * Float.random(in: 0.85...1.0, using: &generator)
        voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
        try? voice.playAudio()
        scheduleIdleStop()
    }

    @discardableResult
    private func startEngineIfNeeded() -> Bool {
        if engine.isRunning { return true }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    private func scheduleIdleStop() {
        idleTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self else { return }
            for voice in self.voices { voice.stop() }
            self.engine.stop()
        }
        idleTimer = timer
        queue.asyncAfter(deadline: .now() + idleTimeout, execute: timer)
    }

    /// Whether the audio engine is currently running. For diagnostics.
    public var isEngineRunning: Bool {
        queue.sync { engine.isRunning }
    }
}
#endif
