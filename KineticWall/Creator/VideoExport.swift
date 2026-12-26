import AVFoundation
import VideoToolbox

/// Writes an edit as a new video file, in HEVC and with the encoder of the graphics chip.
nonisolated enum VideoExport {
    enum Problem: LocalizedError {
        case encoderUnavailable
        case diskFull
        /// With the reason that macOS gives, if there is one.
        case failed(reason: String?)

        var errorDescription: String? {
            switch self {
            case .encoderUnavailable: String(localized: "This Mac can’t encode a video of this size right now.")
            case .diskFull: String(localized: "The wallpaper can’t be saved, because the disk is full.")
            case .failed(let reason?): String(localized: "The wallpaper can’t be saved. macOS says: \(reason)")
            case .failed(nil): String(localized: "The wallpaper can’t be saved.")
            }
        }

        /// Turns what macOS reports into something that can be shown to the user.
        init(_ error: (any Error)?) {
            switch error {
            case let problem as Problem: self = problem
            case let error as AVError where error.code == .diskFull: self = .diskFull
            case let error as CocoaError where error.code == .fileWriteOutOfSpace: self = .diskFull
            case let error?: self = .failed(reason: (error as NSError).localizedFailureReason ?? error.localizedDescription)
            case nil: self = .failed(reason: nil)
            }
        }
    }

    /// Writes the wallpaper frame by frame. Cancelling the task stops it and leaves no file behind.
    ///
    /// - Parameter progress: Called with the finished share, from 0 to 1.
    @concurrent
    static func write(
        _ video: EditedVideo, to file: URL, metadata: [AVMetadataItem] = [], progress: @MainActor (Double) -> Void
    ) async throws {
        let reader = try AVAssetReader(asset: video.timeline)
        let output = AVAssetReaderVideoCompositionOutput(
            videoTracks: try await video.timeline.loadTracks(withMediaType: .video),
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        )
        output.videoComposition = video.drawing
        let frames = reader.outputProvider(for: output)

        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        writer.metadata = metadata
        let settings = settings(for: video)
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw Problem.encoderUnavailable }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        // Times are written as multiples of this. With it, every frame lasts exactly as long as the others.
        input.mediaTimeScale = video.timing.frameDuration.timescale
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)

        do {
            try writer.start()
            writer.startSession(atSourceTime: .zero)
            try reader.start()
            let count = video.timing.frames
            for index in 0..<count {
                try Task.checkCancellation()
                guard case .pixelBuffer(let picture)? = try await frames.next()?.content else { throw Problem(reader.error) }
                try await receiver.append(picture, with: CMTimeMultiply(video.timing.frameDuration, multiplier: Int32(index)))
                // A hundred steps are enough for a progress bar.
                if (index + 1) * 100 / count != index * 100 / count { await progress(Double(index + 1) / Double(count)) }
            }
            receiver.finish()
            writer.endSession(atSourceTime: video.timing.duration)
            await writer.finishWriting()
            guard writer.status == .completed else { throw Problem(writer.error) }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: file)
            try Task.checkCancellation()
            throw Problem(error)
        }
    }

    private static func settings(for video: EditedVideo) -> [String: Any] {
        let size = video.drawing.renderSize
        return [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            // The processor would take many times longer. macOS reports an error if the chip can't do it.
            AVVideoEncoderSpecificationKey: [
                kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true,
            ],
            AVVideoCompressionPropertiesKey: [
                // As much data as the picture needs. A measured 4K clip looked the same as its original (47 dB)
                // and took up less space.
                kVTCompressionPropertyKey_Quality as String: 0.75,
                AVVideoExpectedSourceFrameRateKey: Int(video.timing.framesPerSecond.rounded()),
            ],
        ]
    }
}
