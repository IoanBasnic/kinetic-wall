import AVFoundation

/// Opens video files for use as wallpaper.
nonisolated enum VideoFile {
    enum Problem: LocalizedError, Equatable {
        case missing(file: String)
        case unreadable(file: String)
        case noPicture(file: String)

        var errorDescription: String? {
            switch self {
            case .missing(let file):
                String(localized: "“\(file)” can’t be found. It may have been moved or deleted.")
            case .unreadable(let file):
                String(localized: "“\(file)” can’t be played. Choose an MP4 or MOV video that opens in QuickTime Player.")
            case .noPicture(let file):
                String(localized: "“\(file)” has no picture to show.")
            }
        }
    }

    /// What a video file says about itself.
    struct Details: Equatable, Sendable {
        /// As shown on screen, so an upright video is taller than wide.
        let width: Int
        let height: Int
        /// In seconds.
        let duration: Double
        let frameRate: Double
        /// How long one frame is visible, as exactly as the file says it.
        let frameDuration: CMTime
        /// Empty if the file doesn't name one.
        let creator: String
    }

    /// A video made ready to play as wallpaper.
    struct Loop {
        /// The picture without its sound, many times in a row.
        let picture: AVComposition
        /// Makes the player show fewer frames. Nil if the video has few enough already.
        let fewerFrames: AVVideoComposition?
    }

    /// Repetitions fill at least this many seconds, unless the video is so short that it takes too many.
    private static let loopDuration = 600.0
    private static let mostRepetitions = 1000.0

    /// Reads what the file says about itself, and checks that it can be played.
    @concurrent
    static func details(of url: URL) async throws -> Details {
        try await reading(url) { video, track in
            let (time, size, transform, frameRate, shortest) = try await track.load(
                .timeRange, .naturalSize, .preferredTransform, .nominalFrameRate, .minFrameDuration
            )
            guard time.duration > .zero, frameRate > 0 else { throw Problem.noPicture(file: url.lastPathComponent) }
            let shown = shownSize(size, transform)
            // Phones record with an uneven rhythm. Their shortest frame says nothing about the others.
            let isEven = shortest.isNumeric && abs(shortest.seconds * Double(frameRate) - 1) < 0.02
            return try await Details(
                width: Int(shown.width.rounded()), height: Int(shown.height.rounded()),
                duration: time.duration.seconds, frameRate: Double(frameRate),
                frameDuration: isEven ? shortest : CMTime(seconds: 1 / Double(frameRate), preferredTimescale: 90_000),
                creator: creator(of: video)
            )
        }
    }

    /// Opens a video and lines up its repetitions.
    ///
    /// - The repetitions follow each other inside one timeline, where the frames keep their rhythm.
    ///   `AVPlayerLooper` alone can skip a frame each time it starts over.
    /// - The sound is left out, because muting is not enough. A muted sound track still keeps the Mac
    ///   from going to sleep, and one that outlasts the picture would freeze the last frame.
    @concurrent
    static func loop(of url: URL) async throws -> Loop {
        let file = url.lastPathComponent
        return try await reading(url) { _, track in
            let (once, size, transform, frameRate) = try await track.load(
                .timeRange, .naturalSize, .preferredTransform, .nominalFrameRate
            )
            let picture = AVMutableComposition()
            guard once.duration > .zero,
                  let copy = picture.addMutableTrack(withMediaType: .video, preferredTrackID: track.trackID)
            else { throw Problem.noPicture(file: file) }
            // Keeps videos filmed upright from lying on their side.
            copy.preferredTransform = transform
            picture.naturalSize = shownSize(size, transform)
            try copy.insertTimeRange(once, of: track, at: .zero)
            guard let oneRepetition = picture.copy() as? AVComposition else { throw Problem.unreadable(file: file) }
            let repetitions = min((loopDuration / once.duration.seconds).rounded(.up), mostRepetitions)
            for _ in 1..<Int(max(repetitions, 1)) {
                try copy.insertTimeRange(once, of: track, at: copy.timeRange.end)
            }
            let fewerFrames = try await fewerFrames(
                of: oneRepetition, frameRate: Double(frameRate), lasting: copy.timeRange.end
            )
            guard let loop = picture.copy() as? AVComposition else { throw Problem.unreadable(file: file) }
            return Loop(picture: loop, fewerFrames: fewerFrames)
        }
    }

    /// Opens a file and passes on its picture. Every failure becomes a `Problem` with a message for the user.
    static func reading<Result>(
        _ url: URL, _ body: (AVURLAsset, AVAssetTrack) async throws -> Result
    ) async throws -> Result {
        let file = url.lastPathComponent
        guard (try? url.checkResourceIsReachable()) == true else { throw Problem.missing(file: file) }
        do {
            // A track refers to its video weakly, so the video has to stay around until the end.
            let video = AVURLAsset(url: url)
            defer { withExtendedLifetime(video) {} }
            guard try await video.load(.isPlayable) else { throw Problem.unreadable(file: file) }
            guard let track = try await video.loadTracks(withMediaType: .video).first else {
                throw Problem.noPicture(file: file)
            }
            return try await body(video, track)
        } catch let problem as Problem {
            throw problem
        } catch {
            try Task.checkCancellation()
            throw Problem.unreadable(file: file)
        }
    }

    private static func shownSize(_ size: CGSize, _ transform: CGAffineTransform) -> CGSize {
        let turned = size.applying(transform)
        return CGSize(width: abs(turned.width), height: abs(turned.height))
    }

    private static func creator(of video: AVURLAsset) async throws -> String {
        let metadata = try await video.load(.commonMetadata)
        for identifier in [AVMetadataIdentifier.commonIdentifierCreator, .commonIdentifierArtist, .commonIdentifierAuthor] {
            for item in AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier) {
                if let name = try await item.load(.stringValue), !name.isEmpty { return name }
            }
        }
        return ""
    }

    /// Keeps every second, third… frame, so that the remaining ones are evenly spaced.
    ///
    /// - Parameters:
    ///   - picture: One repetition.
    ///   - duration: The length of all repetitions. The result has to cover it exactly.
    private static func fewerFrames(
        of picture: AVAsset, frameRate: Double, lasting duration: CMTime
    ) async throws -> AVVideoComposition? {
        let step = Double(PlaybackPolicy.reducedStep(frameRate: frameRate))
        guard step > 1 else { return nil }
        var configuration = try await AVVideoComposition.Configuration(for: picture)
        configuration.frameDuration = CMTime(seconds: step / frameRate, preferredTimescale: 90_000)
        // Otherwise the frame times of the video would win over the duration above.
        configuration.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid

        // How to draw one repetition applies to all of them.
        guard let instruction = configuration.instructions.first as? AVVideoCompositionInstruction else { return nil }
        configuration.instructions = [AVVideoCompositionInstruction(configuration: .init(
            enablePostProcessing: false, layerInstructions: instruction.layerInstructions,
            timeRange: CMTimeRange(start: .zero, duration: duration)
        ))]
        return AVVideoComposition(configuration: configuration)
    }
}
