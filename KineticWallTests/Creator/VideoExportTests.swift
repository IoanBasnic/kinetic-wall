import AVFoundation
import Synchronization
import Testing
@testable import KineticWall

/// Exports numbered clips and reads back what is in the result.
@Suite(.serialized)
struct VideoExportTests {
    /// Deletes everything a test has written.
    private final class Folder {
        let url = FileManager.default.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }
        func file(_ name: String) -> URL { url.appending(path: name) }
    }

    private struct Picture {
        let number: Int?
        let time: CMTime
        /// Red, green and blue at the corners: top left, top right, bottom left, bottom right.
        let corners: [SIMD3<Double>]
    }

    private let folder: Folder

    init() throws { folder = try Folder() }

    private func write(_ clip: TestVideo, _ name: String = "clip.mov") async throws -> URL {
        let url = folder.file(name)
        try await clip.write(to: url)
        return url
    }

    private func export(_ edit: VideoEdit, of file: URL) async throws -> URL {
        let result = folder.file("result-\(UUID().uuidString).mov"), details = try await VideoFile.details(of: file)
        try await VideoExport.write(try await .finished(edit, of: file, details: details), to: result) { _ in }
        return result
    }

    /// Every picture in a file, as a player would show it.
    private func pictures(in file: URL, of clip: TestVideo) async throws -> [Picture] {
        let video = AVURLAsset(url: file), track = try #require(try await video.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: video)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        let samples = reader.outputProvider(for: output)
        try reader.start()
        var pictures: [Picture] = []
        while let sample = try await samples.next() {
            guard case .pixelBuffer(let buffer) = sample.content else { continue }
            pictures.append(buffer.withUnsafeBuffer { Picture(number: clip.frameNumber(in: $0), time: sample.presentationTimeStamp, corners: Self.corners(of: $0)) })
        }
        return pictures
    }

    private static func corners(of buffer: CVPixelBuffer) -> [SIMD3<Double>] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        return [(4, 4), (width - 5, 4), (4, height - 5), (width - 5, height - 5)].map { x, y in
            let pixel = base + y * row + x * 4
            func value(_ byte: Int) -> Double { Double(pixel.load(fromByteOffset: byte, as: UInt8.self)) / 255 }
            return SIMD3(value(2), value(1), value(0))
        }
    }

    // MARK: Time

    @Test func trimmingTakesExactlyTheChosenFrames() async throws {
        let clip = TestVideo(size: Clips.small.size, frameCount: 120, soundDuration: 4)
        let result = try await export(VideoEdit(start: 1, end: 3), of: try await write(clip))
        let pictures = try await pictures(in: result, of: clip)
        #expect(pictures.map(\.number) == Array(30..<90))
        #expect(pictures.map(\.time) == (0..<60).map { CMTime(value: $0, timescale: 30) })

        let video = AVURLAsset(url: result), tracks = try await video.load(.tracks)
        #expect(tracks.map(\.mediaType) == [.video], "The sound is left out")
        #expect(try await video.load(.duration) == CMTime(value: 2, timescale: 1), "The last frame lasts as long as the others")
        let format = try #require(try await tracks[0].load(.formatDescriptions).first)
        #expect(format.mediaSubType == .hevc)
        #expect(try await tracks[0].load(.naturalSize) == clip.size)
    }

    /// The numbers of the frames that are left, at different speeds.
    @Test(arguments: [
        (0.25, Array(0..<24)), (0.5, Array(0..<24)), (0.75, Array(0..<24)), (1, Array(0..<24)),
        (1.25, [0, 1, 2, 4, 5, 6, 7, 9, 10, 11, 12, 14, 15, 16, 17, 19, 20, 21, 22]), (1.5, [0, 1, 3, 4, 6, 7, 9, 10, 12, 13, 15, 16, 18, 19, 21, 22]),
        (2, Array(stride(from: 0, to: 24, by: 2))), (3, Array(stride(from: 0, to: 24, by: 3))), (4, Array(stride(from: 0, to: 24, by: 4))),
    ] as [(Double, [Int])])
    func speedPicksFramesEvenly(speed: Double, numbers: [Int]) async throws {
        let clip = TestVideo(size: Clips.small.size, frameCount: 24)
        let pictures = try await pictures(in: try await export(VideoEdit(start: 0, end: 0.8, speed: speed), of: try await write(clip)), of: clip)
        #expect(pictures.map(\.number) == numbers)
        let steps = zip(pictures, pictures.dropFirst()).map { $1.time - $0.time }
        #expect(steps.allSatisfy { abs($0.seconds - (speed < 1 ? 1 / 30 / speed : 1 / 30)) < 0.0002 })
    }

    @Test func aFastOriginalLosesEverySecondFrame() async throws {
        let clip = TestVideo(size: Clips.small.size, framesPerSecond: 120, frameCount: 48)
        let pictures = try await pictures(in: try await export(VideoEdit(start: 0, end: 0.4), of: try await write(clip)), of: clip)
        #expect(pictures.map(\.number) == Array(stride(from: 0, to: 48, by: 2)))
        #expect(pictures.last?.time == CMTime(value: 23, timescale: 60))
    }

    @Test func theCrossfadeContinuesTheOriginalAcrossTheLoop() async throws {
        let numbered = TestVideo(size: Clips.small.size, frameCount: 90), edit = VideoEdit(start: 0.5, end: 2.5, crossfade: 0.5)
        let pictures = try await pictures(in: try await export(edit, of: try await write(numbered)), of: numbered)
        #expect(pictures.count == 45)
        #expect(pictures.last?.number == 59)
        #expect(pictures.first?.number == 60, "What came after the last frame in the original")
        #expect(pictures.dropFirst(15).map(\.number) == Array(30..<60), "After the fade nothing is mixed")

        // The brightness shows how much of both is in the mix.
        let gray = TestVideo(size: Clips.small.size, frameCount: 90, pattern: .brightness)
        let mixed = try await self.pictures(in: try await export(edit, of: try await write(gray, "gray.mov")), of: gray)
        for index in 0..<15 {
            let progress = Double(index) / 15, end = Double(60 + index) / 89, beginning = Double(15 + index) / 89
            let expected = end * (1 - progress) + beginning * progress
            #expect(abs(mixed[index].corners[0].x - expected) < 0.03, "Frame \(index): \(mixed[index].corners[0].x) instead of \(expected)")
        }
    }

    // MARK: Picture

    /// Where the corners of the result were in the original, from 0 to 1, read from their colors.
    private func positions(_ edit: VideoEdit, of file: URL, clip: TestVideo) async throws -> (size: CGSize, topLeft: CGPoint, bottomRight: CGPoint) {
        let result = try await export(edit, of: file), corners = try #require(try await pictures(in: result, of: clip).first).corners
        let track = try #require(try await AVURLAsset(url: result).loadTracks(withMediaType: .video).first)
        #expect(abs(corners[0].x - corners[2].x) < 0.03 && abs(corners[0].y - corners[1].y) < 0.03, "Nothing is slanted")
        return (try await track.load(.naturalSize), CGPoint(x: corners[0].x, y: corners[0].y), CGPoint(x: corners[3].x, y: corners[3].y))
    }

    private func close(_ a: CGPoint, _ x: Double, _ y: Double) -> Bool { abs(a.x - x) < 0.03 && abs(a.y - y) < 0.03 }

    @Test func croppingShowsTheChosenPart() async throws {
        let clip = TestVideo(size: CGSize(width: 1280, height: 720), frameCount: 3, pattern: .position), file = try await write(clip)
        let whole = try await positions(VideoEdit(start: 0, end: 0.1), of: file, clip: clip)
        #expect(whole.size == clip.size && close(whole.topLeft, 0, 0) && close(whole.bottomRight, 1, 1), "\(whole)")

        let square = try await positions(VideoEdit(start: 0, end: 0.1, aspectRatio: 1), of: file, clip: clip)
        #expect(square.size == CGSize(width: 720, height: 720))
        #expect(close(square.topLeft, 280.0 / 1280, 0) && close(square.bottomRight, 1000.0 / 1280, 1))

        let corner = try await positions(VideoEdit(start: 0, end: 0.1, zoom: 2, center: CGPoint(x: 1, y: 0)), of: file, clip: clip)
        #expect(corner.size == CGSize(width: 640, height: 360))
        #expect(close(corner.topLeft, 0.5, 0) && close(corner.bottomRight, 1, 0.5))
    }

    @Test func largeVideosAreMadeSmaller() async throws {
        let clip = TestVideo(size: CGSize(width: 2560, height: 1440), frameCount: 3, pattern: .position)
        let result = try await positions(VideoEdit(start: 0, end: 0.1, limit: .fullHD), of: try await write(clip), clip: clip)
        #expect(result.size == CGSize(width: 1920, height: 1080) && close(result.topLeft, 0, 0) && close(result.bottomRight, 1, 1))
    }

    /// Phones store upright videos lying on their side, with a note to turn them.
    @Test(arguments: [(90.0, 0.0, 1.0), (180, 1, 1), (270, 1, 0)])
    func turnedVideosAreCroppedAsTheyAppear(degrees: Double, redAtTopLeft: Double, greenAtTopLeft: Double) async throws {
        let clip = TestVideo(size: CGSize(width: 1280, height: 720), frameCount: 3, pattern: .position)
        let source = AVURLAsset(url: try await write(clip)), turned = AVMutableComposition()
        let track = try #require(try await source.loadTracks(withMediaType: .video).first)
        let copy = try #require(turned.addMutableTrack(withMediaType: .video, preferredTrackID: 1))
        try await copy.insertTimeRange(track.load(.timeRange), of: track, at: .zero)
        copy.preferredTransform = CGAffineTransform(rotationAngle: degrees * .pi / 180)
        let file = folder.file("turned.mov")
        try await #require(AVAssetExportSession(asset: turned, presetName: AVAssetExportPresetPassthrough)).export(to: file, as: .mov)

        let isUpright = degrees != 180, details = try await VideoFile.details(of: file)
        #expect(details.width == (isUpright ? 720 : 1280) && details.height == (isUpright ? 1280 : 720))
        let whole = try #require(try await pictures(in: try await export(VideoEdit(start: 0, end: 0.1), of: file), of: clip).first).corners[0]
        #expect(abs(whole.x - redAtTopLeft) < 0.03 && abs(whole.y - greenAtTopLeft) < 0.03, "The corner that is up is \(whole)")
        let zoomed = try await export(VideoEdit(start: 0, end: 0.1, zoom: 2, center: .zero), of: file)
        let corner = try #require(try await pictures(in: zoomed, of: clip).first).corners[0]
        #expect(abs(corner.x - redAtTopLeft) < 0.03 && abs(corner.y - greenAtTopLeft) < 0.03, "Zooming into a corner keeps that corner")
    }

    // MARK: Writing

    @Test func progressGrowsToTheEnd() async throws {
        let clip = TestVideo(size: Clips.small.size, frameCount: 60), file = try await write(clip), seen = Mutex<[Double]>([])
        let details = try await VideoFile.details(of: file)
        try await VideoExport.write(try await .finished(VideoEdit(start: 0, end: 2), of: file, details: details), to: folder.file("result.mov")) { share in
            seen.withLock { $0.append(share) }
        }
        let shares = seen.withLock { $0 }
        #expect(shares.last == 1 && shares.count == 60)
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func cancellingLeavesNothingBehind() async throws {
        let clip = TestVideo(size: Clips.small.size, frameCount: 240), file = try await write(clip), result = folder.file("result.mov")
        let details = try await VideoFile.details(of: file), video = try await EditedVideo.finished(VideoEdit(start: 0, end: 8), of: file, details: details)
        let started = AsyncStream.makeStream(of: Void.self)
        let export = Task { try await VideoExport.write(video, to: result) { _ in started.continuation.yield() } }
        for await _ in started.stream { break }
        export.cancel()
        let end = ContinuousClock.now
        await #expect(throws: CancellationError.self) { try await export.value }
        #expect(end.duration(to: .now) < .seconds(1), "It stops at once")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false)) == ["clip.mov"])
    }

    @Test func aFileThatCannotBeWrittenIsAnError() async throws {
        let clip = TestVideo(size: Clips.small.size, frameCount: 6), file = try await write(clip), details = try await VideoFile.details(of: file)
        let video = try await EditedVideo.finished(VideoEdit(start: 0, end: 0.2), of: file, details: details)
        await #expect(throws: (any Error).self) { try await VideoExport.write(video, to: folder.file("missing folder/result.mov")) { _ in } }
    }
}
