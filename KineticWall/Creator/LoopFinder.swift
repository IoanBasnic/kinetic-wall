import AVFoundation

/// Finds the moment where starting over is least noticeable.
nonisolated enum LoopFinder {
    struct Match: Equatable, Sendable {
        /// In seconds of the original.
        let end: Double
        /// Whether the jump is no bigger than the usual change from one frame to the next.
        let isSeamless: Bool
    }

    /// A few frames in a row, because a similar picture is not enough. A swing on its way up looks the same
    /// for a moment as on its way down.
    private static let framesToCompare = 5

    /// Looks for a moment near the loop point after which the original looks like it does after the start.
    ///
    /// - Parameter radius: How far to look, in seconds.
    @concurrent
    static func bestEnd(
        for edit: VideoEdit, of file: URL, details: VideoFile.Details, radius: Double = 2
    ) async throws -> Match? {
        let frame = details.frameDuration.seconds, extra = Double(framesToCompare) * frame
        let start = try await frames(edit, from: edit.start, to: edit.start + extra, of: file, details: details)
        let first = max(edit.end - radius, edit.start + VideoEdit.shortestLength * edit.speed)
        let candidates = try await frames(edit, from: first, to: edit.end + radius + extra, of: file, details: details)
        guard start.pictures.count == framesToCompare, candidates.pictures.count > framesToCompare else { return nil }

        let differences = (0...candidates.pictures.count - framesToCompare).map { offset in
            zip(start.pictures, candidates.pictures[offset...]).map(difference).reduce(0, +) / Double(framesToCompare)
        }
        // Among equally good moments, the nearest one wins.
        let times = differences.indices.map { candidates.start + Double($0) * candidates.step }
        let best = differences.indices.min { a, b in
            differences[a] + abs(times[a] - edit.end) * 0.0001 < differences[b] + abs(times[b] - edit.end) * 0.0001
        }
        guard let best else { return nil }
        let usual = zip(start.pictures, start.pictures.dropFirst()).map(difference).max() ?? 0
        return Match(end: times[best], isSeamless: differences[best] <= max(usual * 1.5, 0.01))
    }

    /// The part of the picture that is used, very small, for a range of the original.
    private static func frames(
        _ edit: VideoEdit, from start: Double, to end: Double, of file: URL, details: VideoFile.Details
    ) async throws -> (pictures: [[UInt8]], start: Double, step: Double) {
        var part = edit
        (part.start, part.end, part.speed, part.crossfade) = (start, min(end, details.duration), 1, 0)
        let video = try await EditedVideo.small(part, of: file, details: details, isCropped: true, longestSide: 64)
        let reader = try AVAssetReader(asset: video.timeline)
        let output = AVAssetReaderVideoCompositionOutput(
            videoTracks: try await video.timeline.loadTracks(withMediaType: .video),
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        )
        output.videoComposition = video.drawing
        let samples = reader.outputProvider(for: output)
        try reader.start()
        defer { reader.cancelReading() }
        var pictures: [[UInt8]] = []
        while pictures.count < video.timing.frames, let sample = try await samples.next() {
            try Task.checkCancellation()
            if case .pixelBuffer(let buffer) = sample.content { pictures.append(buffer.withUnsafeBuffer { bytes(of: $0) }) }
        }
        let frame = details.frameDuration.seconds
        return (pictures, Double(video.timing.firstFrame) * frame, video.timing.step * frame)
    }

    private static func bytes(of buffer: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        let width = CVPixelBufferGetWidth(buffer), rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        return (0..<CVPixelBufferGetHeight(buffer)).flatMap { row in
            Array(UnsafeRawBufferPointer(start: base + row * rowBytes, count: width * 4))
        }
    }

    /// The average difference of two pictures, from 0 to 1.
    private static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        let sum = zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        // Every fourth byte is transparency, which never differs.
        return Double(sum) / Double(a.count) * 4 / 3 / 255
    }
}
