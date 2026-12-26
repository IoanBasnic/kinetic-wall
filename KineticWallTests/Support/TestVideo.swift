import AVFoundation
import CoreText

/// Writes short HEVC clips with numbered frames, so a gap in a loop can be seen and measured.
///
/// Every frame shows its number twice: as large digits with a hand that turns once per loop
/// (for people), and as a row of black and white blocks (for tests, see `frameNumber(in:)`).
struct TestVideo {
    var size = CGSize(width: 3840, height: 2160)
    var framesPerSecond: Int32 = 30
    var frameCount = 120
    /// The number on the first frame. Give clips separate ranges to tell them apart.
    var firstFrameNumber = 0
    var background = CGColor(red: 0.05, green: 0.17, blue: 0.40, alpha: 1)
    /// What to draw instead of the plain background and the number.
    var pattern: Pattern?
    /// Adds a tone of this length. Real clips often have sound that outlasts the picture.
    var soundDuration: Double?

    enum Pattern {
        /// Red grows from left to right, and green from top to bottom. So every color tells where it was.
        case position
        /// The gray of a frame tells its number: the first one is black, the last one white.
        case brightness
        /// The gray swings up and down, and is back after this many frames.
        case wave(period: Int)
    }

    var duration: Double { Double(frameCount) / Double(framesPerSecond) }

    func write(to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        guard let soundDuration else {
            try await writePicture(to: url)
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "TestVideo-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let picture = folder.appending(path: "picture.mov")
        let sound = folder.appending(path: "sound.m4a")
        try await writePicture(to: picture)
        try Self.writeTone(to: sound, seconds: soundDuration)
        try await Self.combine(picture: picture, sound: sound, into: url)
    }
}

// MARK: - Picture

extension TestVideo {
    enum WriteError: Error {
        case noDrawingContext
        case noPixelBufferPool
        case noAudioBuffer
        case cannotCombine
    }

    private func writePicture(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: .init(
            pixelFormatType: .init(rawValue: kCVPixelFormatType_32BGRA),
            size: .init(width: Int(size.width), height: Int(size.height))
        ))
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        guard let pool = receiver.pixelBufferPool else { throw WriteError.noPixelBufferPool }

        for index in 0..<frameCount {
            let buffer = try pool.makeMutablePixelBuffer()
            try buffer.withUnsafeBuffer { try draw(frame: index, into: $0) }
            try await receiver.append(
                CVReadOnlyPixelBuffer(buffer),
                with: CMTime(value: CMTimeValue(index), timescale: framesPerSecond)
            )
        }
        receiver.finish()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: framesPerSecond))
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    private func draw(frame index: Int, into buffer: CVPixelBuffer) throws {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { throw WriteError.noDrawingContext }

        if let pattern { return draw(pattern, frame: index, in: context) }
        let number = firstFrameNumber + index
        context.setFillColor(background)
        context.fill(CGRect(origin: .zero, size: size))
        drawHand(turn: Double(index) / Double(frameCount), in: context)
        drawDigits(number, in: context)

        for (block, isWhite) in FrameCode.blocks(for: number).enumerated() {
            context.setFillColor(gray: isWhite ? 1 : 0, alpha: 1)
            context.fill(FrameCode.frame(ofBlock: block, in: size))
        }
    }

    private func draw(_ pattern: Pattern, frame index: Int, in context: CGContext) {
        /// In the color space of the video. Any other would change the numbers.
        func fill(_ red: Double, _ green: Double, _ blue: Double, _ area: CGRect) {
            guard let space = context.colorSpace, let color = CGColor(colorSpace: space, components: [red, green, blue, 1]) else { return }
            context.setFillColor(color)
            context.fill(area)
        }
        switch pattern {
        case .brightness:
            let gray = Double(index) / Double(max(frameCount - 1, 1))
            fill(gray, gray, gray, CGRect(origin: .zero, size: size))
        case .wave(let period):
            let gray = 0.5 + 0.4 * sin(Double(index) / Double(period) * 2 * .pi)
            fill(gray, gray, gray, CGRect(origin: .zero, size: size))
        case .position:
            let steps = 64, cell = CGSize(width: size.width / Double(steps), height: size.height / Double(steps))
            for x in 0..<steps {
                for y in 0..<steps {
                    fill(
                        (Double(x) + 0.5) / Double(steps), 1 - (Double(y) + 0.5) / Double(steps), 0.5,
                        CGRect(x: Double(x) * cell.width, y: Double(y) * cell.height, width: cell.width, height: cell.height)
                    )
                }
            }
        }
    }

    /// Starts at twelve o'clock on the first frame and turns clockwise once per loop.
    private func drawHand(turn: Double, in context: CGContext) {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.62)
        let radius = size.height * 0.28
        let angle = .pi / 2 - turn * 2 * .pi
        context.setStrokeColor(gray: 1, alpha: 0.35)
        context.setLineWidth(size.height * 0.006)
        context.strokeEllipse(in: CGRect(
            x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
        ))
        context.setStrokeColor(red: 1, green: 0.75, blue: 0.2, alpha: 1)
        context.setLineWidth(size.height * 0.018)
        context.setLineCap(.round)
        context.move(to: center)
        context.addLine(to: CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
        context.strokePath()
    }

    private func drawDigits(_ number: Int, in context: CGContext) {
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, size.height * 0.2, nil)
        let text = NSAttributedString(string: String(number), attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
        ])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        context.textPosition = CGPoint(x: (size.width - bounds.width) / 2, y: size.height * 0.55)
        CTLineDraw(line, context)
    }
}

// MARK: - Reading a frame's number back

extension TestVideo {
    /// The number of the frame that `picture` shows, or nil if it doesn't clearly show one.
    /// The clip must fill the picture the way the wallpaper does (aspect fill).
    func frameNumber(in picture: CVPixelBuffer) -> Int? {
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(picture) == kCVPixelFormatType_32BGRA,
              let base = CVPixelBufferGetBaseAddress(picture) else { return nil }

        let width = CVPixelBufferGetWidth(picture)
        let height = CVPixelBufferGetHeight(picture)
        let rowBytes = CVPixelBufferGetBytesPerRow(picture)
        let scale = max(Double(width) / size.width, Double(height) / size.height)

        var blocks: [Bool] = []
        for block in 0..<FrameCode.blockCount {
            let center = FrameCode.frame(ofBlock: block, in: size)
            let x = Int((center.midX - size.width / 2) * scale + Double(width) / 2)
            // Drawing starts at the bottom left, pixel rows at the top.
            let y = Int((size.height / 2 - center.midY) * scale + Double(height) / 2)
            guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
            let green = base.load(fromByteOffset: y * rowBytes + x * 4 + 1, as: UInt8.self)
            switch green {
            case 200...: blocks.append(true)
            case ...55: blocks.append(false)
            default: return nil
            }
        }
        return FrameCode.number(from: blocks)
    }

    /// A frame number as blocks: one white, twelve bits, one parity bit, one black.
    private enum FrameCode {
        static let bitCount = 12
        static let blockCount = bitCount + 3

        static func blocks(for number: Int) -> [Bool] {
            let bits = (0..<bitCount).reversed().map { number >> $0 & 1 == 1 }
            return [true] + bits + [parity(of: bits), false]
        }

        static func number(from blocks: [Bool]) -> Int? {
            guard blocks.count == blockCount, blocks.first == true, blocks.last == false else { return nil }
            let bits = Array(blocks[1...bitCount])
            guard blocks[bitCount + 1] == parity(of: bits) else { return nil }
            return bits.reduce(0) { $0 << 1 | ($1 ? 1 : 0) }
        }

        /// Kept near the middle, so cropping to a narrower or wider display leaves it visible.
        static func frame(ofBlock block: Int, in size: CGSize) -> CGRect {
            let width = size.width * 0.5 / Double(blockCount)
            return CGRect(
                x: size.width * 0.25 + Double(block) * width, y: size.height * 0.2,
                width: width, height: size.height * 0.06
            )
        }

        private static func parity(of bits: [Bool]) -> Bool {
            bits.count { $0 }.isMultiple(of: 2)
        }
    }
}

// MARK: - Sound

extension TestVideo {
    static func writeTone(to url: URL, seconds: Double) throws {
        let sampleRate = 44_100.0
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
        ])
        let frames = AVAudioFrameCount(seconds * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { throw WriteError.noAudioBuffer }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            samples[frame] = Float(sin(Double(frame) / sampleRate * 440 * 2 * .pi) * 0.1)
        }
        try file.write(from: buffer)
        file.close()
    }

    private static func combine(picture: URL, sound: URL, into url: URL) async throws {
        let composition = AVMutableComposition()
        // A track refers to its asset weakly, so the assets must outlive the export.
        let sources = [(AVURLAsset(url: picture), AVMediaType.video), (AVURLAsset(url: sound), .audio)]
        for (asset, type) in sources {
            guard let track = try await asset.loadTracks(withMediaType: type).first,
                  let copy = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw WriteError.cannotCombine }
            try await copy.insertTimeRange(track.load(.timeRange), of: track, at: .zero)
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw WriteError.cannotCombine
        }
        try await export.export(to: url, as: .mov)
        withExtendedLifetime(sources) {}
    }
}
