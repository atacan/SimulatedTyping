import AppKit
import AVFoundation
import ImageIO
import SimulatedTyping
import UniformTypeIdentifiers

/// What one frame shows.
struct Frame: Equatable {
    /// Index into the storyboard; `nil` for the closing card.
    var scene: Int?
    var text = ""
    var caretVisible = false
}

@main
@MainActor
enum MakeVideo {
    /// The picture is laid out in points and rendered at `videoScale` for the video.
    static let size = CGSize(width: 800, height: 450)
    static let videoScale: CGFloat = 2
    static let framesPerSecond = 60
    static let gifFrameStep = 4   // 15 frames per second
    static let sampleRate = 44_100.0
    static let lead = 0.7
    static let closingCard = 2.5

    static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Video/build")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // 1. Let real sessions type every scene on a virtual clock.
        var scenes: [(start: Double, end: Double, keys: [Key])] = []
        var time = 0.0
        for scene in storyboard {
            var keys: [Key]
            if let wanted = scene.backspaces {
                keys = try await record(
                    script: scene.script, gap: scene.gap, configuration: scene.configuration, backspaces: wanted)
            } else {
                keys = try await record(script: scene.script, gap: scene.gap, configuration: scene.configuration)
            }
            for index in keys.indices { keys[index].time += time + lead }
            let end = (keys.last?.time ?? time) + scene.tail
            scenes.append((time, end, keys))
            time = end
        }
        let duration = time + closingCard
        let frameCount = Int(duration * Double(framesPerSecond))

        func frame(at index: Int) -> Frame {
            let time = Double(index) / Double(framesPerSecond)
            guard let sceneIndex = scenes.firstIndex(where: { time < $0.end }) else { return Frame() }
            let scene = scenes[sceneIndex]
            let last = scene.keys.last { $0.time <= time }
            // The caret is steady while typing and blinks when idle.
            let idle = time - (last?.time ?? scene.start)
            return Frame(scene: sceneIndex, text: last?.text ?? "", caretVisible: Int(idle / 0.5) % 2 == 0)
        }

        // 2. Sound: the same samples the player would play, mixed at the key-down times.
        var generator = SeededGenerator(seed: 42)
        var mix = [Float](repeating: 0, count: Int(duration * sampleRate))
        for (scene, timeline) in zip(storyboard, scenes) {
            var variants: [KeySoundKind: [[Float]]] = [:]
            for kind in KeySoundKind.allCases {
                variants[kind] = (0..<6).map { _ in
                    scene.preset.samples(for: kind, sampleRate: sampleRate, using: &generator)
                }
            }
            for key in timeline.keys {
                guard let kind = key.sound, let samples = variants[kind]?.randomElement(using: &generator) else { continue }
                let start = Int(key.time * sampleRate)
                for (offset, sample) in samples.enumerated() where start + offset < mix.count {
                    mix[start + offset] += sample
                }
            }
        }

        // 3. Video with sound.
        let videoURL = directory.appendingPathComponent("demo.mp4")
        try? FileManager.default.removeItem(at: videoURL)
        let pixelWidth = Int(size.width * videoScale)
        let pixelHeight = Int(size.height * videoScale)
        let writer = try AVAssetWriter(outputURL: videoURL, fileType: .mp4)
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: pixelWidth,
            AVVideoHeightKey: pixelHeight,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: pixelWidth,
            kCVPixelBufferHeightKey as String: pixelHeight,
        ])
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128_000,
        ])
        writer.add(videoInput)
        writer.add(audioInput)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        var audioPosition = 0
        for index in 0..<frameCount {
            try await waitUntilReady(videoInput)
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pixelBuffer)
            guard let pixelBuffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let context = CGContext(
                data: CVPixelBufferGetBaseAddress(pixelBuffer), width: pixelWidth, height: pixelHeight,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer), space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) {
                draw(frame(at: index), in: context, scale: videoScale)
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(framesPerSecond)))

            // Keep the two tracks interleaved, or the writer stops accepting one of them:
            // after each frame of picture, its sound.
            let end = index == frameCount - 1
                ? mix.count
                : min(mix.count, Int(Double(index + 1) / Double(framesPerSecond) * sampleRate))
            if end > audioPosition {
                try await waitUntilReady(audioInput)
                audioInput.append(try sampleBuffer(mix[audioPosition..<end], at: audioPosition))
                audioPosition = end
            }
        }
        videoInput.markAsFinished()
        audioInput.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        if let error = writer.error { throw error }

        // 4. A silent GIF of the same frames. Frames that look the same are merged into one longer one.
        var gifFrames: [(frame: Frame, delay: Double)] = []
        for index in stride(from: 0, to: frameCount, by: gifFrameStep) {
            let next = frame(at: index)
            let delay = Double(gifFrameStep) / Double(framesPerSecond)
            if let last = gifFrames.last, last.frame == next {
                gifFrames[gifFrames.count - 1].delay += delay
            } else {
                gifFrames.append((next, delay))
            }
        }
        let gifURL = directory.appendingPathComponent("demo.gif")
        guard let destination = CGImageDestinationCreateWithURL(
            gifURL as CFURL, UTType.gif.identifier as CFString, gifFrames.count, nil
        ) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        for (frame, delay) in gifFrames {
            guard let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { continue }
            draw(frame, in: context, scale: 1)
            guard let image = context.makeImage() else { continue }
            CGImageDestinationAddImage(destination, image, [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay,
                ]
            ] as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }

        for (index, timeline) in scenes.enumerated() {
            let backspaces = timeline.keys.count { $0.sound == .backspace }
            print(String(format: "scene %d: %.1f s to %.1f s, %d keys, %d backspaces",
                         index + 1, timeline.start, timeline.end, timeline.keys.count, backspaces))
        }
        print(String(format: "%.1f s, %d video frames, %d gif frames", duration, frameCount, gifFrames.count))
        print(videoURL.path)
        print(gifURL.path)
    }

    /// Waits until the writer accepts more data for this track, and gives up rather than hang.
    static func waitUntilReady(_ input: AVAssetWriterInput) async throws {
        var waited = 0
        while !input.isReadyForMoreMediaData {
            guard waited < 5000 else { throw CocoaError(.fileWriteUnknown) }
            try await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
    }

    /// Wraps mono samples as a stereo 16-bit sample buffer starting at sample `position`.
    static func sampleBuffer(_ samples: ArraySlice<Float>, at position: Int) throws -> CMSampleBuffer {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 2, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.int16ChannelData?[0]
        else { throw CocoaError(.fileWriteUnknown) }
        for (index, sample) in samples.enumerated() {
            let value = Int16(max(-1, min(1, sample)) * 32_767)
            data[index * 2] = value
            data[index * 2 + 1] = value
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
            presentationTimeStamp: CMTime(value: CMTimeValue(position), timescale: CMTimeScale(sampleRate)),
            decodeTimeStamp: .invalid
        )
        var result: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
            formatDescription: format.formatDescription, sampleCount: CMItemCount(samples.count),
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &result
        )
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        let status = CMSampleBufferSetDataBufferFromAudioBufferList(
            result, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, bufferList: buffer.audioBufferList
        )
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return result
    }

    // MARK: Drawing

    static func draw(_ frame: Frame, in context: CGContext, scale: CGFloat) {
        context.saveGState()
        defer { context.restoreGState() }
        // Points, with the origin at the top left.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        defer { NSGraphicsContext.current = previous }

        let margin: CGFloat = 44
        guard let sceneIndex = frame.scene else {
            let theme = Theme.dark
            context.setFillColor(theme.background.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            drawCentered("SimulatedTyping", font: .systemFont(ofSize: 44, weight: .bold), color: theme.foreground, y: 150)
            drawCentered("A Swift package for macOS", font: .systemFont(ofSize: 20), color: theme.dim, y: 215)
            drawCentered("github.com/atacan/SimulatedTyping",
                         font: .monospacedSystemFont(ofSize: 17, weight: .regular), color: theme.accent, y: 262)
            return
        }
        let scene = storyboard[sceneIndex]
        let theme = scene.theme
        context.setFillColor(theme.background.cgColor)
        context.fill(CGRect(origin: .zero, size: size))

        // Header: the package name on the left, the sound on the right.
        let small = NSFont.systemFont(ofSize: 14, weight: .medium)
        NSAttributedString(string: "SimulatedTyping", attributes: [.font: small, .foregroundColor: theme.dim])
            .draw(at: CGPoint(x: margin, y: 30))
        let sound = NSAttributedString(
            string: "♪ \(scene.soundName)", attributes: [.font: small, .foregroundColor: theme.accent])
        sound.draw(at: CGPoint(x: size.width - margin - sound.size().width, y: 30))

        NSAttributedString(string: scene.caption, attributes: [
            .font: NSFont.systemFont(ofSize: 22, weight: .semibold), .foregroundColor: theme.foreground,
        ]).draw(at: CGPoint(x: margin, y: 62))

        context.setFillColor(theme.dim.withAlphaComponent(0.25).cgColor)
        context.fill(CGRect(x: margin, y: 108, width: size.width - 2 * margin, height: 1))

        // The typed text and its caret.
        let origin = CGPoint(x: margin, y: 140)
        let storage = NSTextStorage(string: frame.text, attributes: [.font: theme.font, .foregroundColor: theme.foreground])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: size.width - 2 * margin, height: 10_000))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let glyphs = layout.glyphRange(for: container)
        layout.drawGlyphs(forGlyphRange: glyphs, at: origin)

        if frame.caretVisible {
            var caret = CGRect(x: 0, y: 0, width: 2.5, height: layout.defaultLineHeight(for: theme.font))
            if glyphs.length > 0 {
                if frame.text.last?.isNewline == true {
                    caret.origin.y = layout.extraLineFragmentRect.minY
                } else {
                    let last = NSRange(location: glyphs.upperBound - 1, length: 1)
                    caret.origin.x = layout.boundingRect(forGlyphRange: last, in: container).maxX + 1
                    caret.origin.y = layout.lineFragmentRect(forGlyphAt: last.location, effectiveRange: nil).minY
                }
            }
            context.setFillColor(theme.accent.cgColor)
            context.fill(caret.offsetBy(dx: origin.x, dy: origin.y))
        }

        NSAttributedString(string: scene.code, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .regular), .foregroundColor: theme.dim,
        ]).draw(at: CGPoint(x: margin, y: size.height - 56))
    }

    static func drawCentered(_ string: String, font: NSFont, color: NSColor, y: CGFloat) {
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        text.draw(at: CGPoint(x: (size.width - text.size().width) / 2, y: y))
    }
}
