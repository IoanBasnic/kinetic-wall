import AVFoundation

/// Reads a video again and again, as one endless sequence of pictures.
///
/// The pictures stay compressed, as they are in the file. Who shows them decodes them.
nonisolated final class LoopingVideo {
    enum Problem: Error {
        case noPicture
        case unreadable
    }

    /// One time through the file.
    private struct Pass {
        /// Has to stay around as long as its output is used.
        let reader: AVAssetReader
        let output: AVAssetReaderOutput
    }

    /// How much earlier the pictures are decoded. The layer begins at the time that a picture names for it, and in
    /// many videos that is, for one in four, two frames after it should be visible. On a busy Mac these pictures
    /// never appeared. A larger reserve takes no more memory, because the layer limits that itself.
    private static let headStart = CMTime(value: 1, timescale: 2)

    let file: URL
    /// Leaves out frames evenly, as the desktop does on battery power.
    var showsFewerFrames = false

    private let asset: AVURLAsset
    private let track: AVAssetTrack
    private let start: CMTime
    private let duration: CMTime
    private let frameRate: Double
    /// Set only for videos that were filmed upright or upside down. They have to be drawn the right way round.
    private let drawing: AVVideoComposition?

    private var pass: Pass
    /// Opened ahead of time, so that no pause is visible between two repetitions.
    private var nextPass: Pass?
    /// Where the current repetition begins on the endless timeline.
    private var passStart = CMTime.zero
    private var picturesInPass = 0
    /// The latest time that was handed out.
    private(set) var position = CMTime.zero

    init(_ file: URL) async throws {
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Problem.noPicture }
        let (range, frameRate, transform) = try await track.load(.timeRange, .nominalFrameRate, .preferredTransform)
        guard range.duration > .zero, frameRate > 0 else { throw Problem.noPicture }
        let drawing = transform.isIdentity ? nil : AVVideoComposition(configuration: try await .init(for: asset))
        (self.file, self.asset, self.track, self.drawing) = (file, asset, track, drawing)
        (start, duration, self.frameRate) = (range.start, range.duration, Double(frameRate))
        pass = try Self.open(asset, track, drawing)
    }

    deinit { close() }

    func close() {
        pass.reader.cancelReading()
        nextPass?.reader.cancelReading()
    }

    /// The next picture, with its time on the endless timeline.
    func next() throws -> CMSampleBuffer {
        while true {
            if let sample = pass.output.copyNextSampleBuffer() {
                // Some entries are only markers without a picture.
                guard sample.numSamples > 0, sample.outputPresentationTimeStamp.isNumeric else { continue }
                picturesInPass += 1
                return try placed(sample)
            }
            guard pass.reader.status == .completed, picturesInPass > 0 else { throw pass.reader.error ?? Problem.unreadable }
            passStart = passStart + duration
            picturesInPass = 0
            pass = try nextPass ?? Self.open(asset, track, drawing)
            nextPass = nil
        }
    }

    /// To be called when there is time.
    func prepareNextPass() {
        if nextPass == nil { nextPass = try? Self.open(asset, track, drawing) }
    }

    private static func open(_ asset: AVURLAsset, _ track: AVAssetTrack, _ drawing: AVVideoComposition?) throws -> Pass {
        let reader = try AVAssetReader(asset: asset), output: AVAssetReaderOutput
        if let drawing {
            let drawn = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            ])
            drawn.videoComposition = drawing
            output = drawn
        } else {
            output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        }
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Problem.unreadable }
        reader.add(output)
        try reader.start()
        return Pass(reader: reader, output: output)
    }

    private func placed(_ sample: CMSampleBuffer) throws -> CMSampleBuffer {
        // In a trimmed video, a picture has two times: one in the original recording, and one after trimming.
        let time = sample.outputPresentationTimeStamp - start, place = passStart + time
        let shift = place - sample.presentationTimeStamp
        position = max(position, place)
        let timing = try sample.sampleTimingInfos().map { timing in
            // Without reordered frames, only the time for showing is given.
            let decoding = timing.decodeTimeStamp.isNumeric ? timing.decodeTimeStamp : timing.presentationTimeStamp
            return CMSampleTimingInfo(
                duration: timing.duration, presentationTimeStamp: timing.presentationTimeStamp + shift,
                decodeTimeStamp: drawing == nil ? decoding + shift - Self.headStart : .invalid
            )
        }
        let placed = try CMSampleBuffer(copying: sample, withNewTiming: timing)
        try placed.setOutputPresentationTimeStamp(place)
        // A trimmed video can contain pictures from before its start. They are needed to decode the others.
        let isInside = time >= .zero && time < duration
        if !isInside || (showsFewerFrames && !Self.staysInReduced(time.seconds, frameRate: frameRate)) {
            for index in placed.sampleAttachments.indices { placed.sampleAttachments[index][.doNotDisplay] = true }
        }
        return placed
    }

    /// Whether the frame at a time, in seconds, is one of those that remain when fewer are shown.
    static func staysInReduced(_ time: Double, frameRate: Double) -> Bool {
        Int((time * frameRate).rounded()).isMultiple(of: PlaybackPolicy.reducedStep(frameRate: frameRate))
    }
}
