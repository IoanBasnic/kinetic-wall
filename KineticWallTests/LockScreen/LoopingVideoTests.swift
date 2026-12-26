import AVFoundation
import Testing
@testable import KineticWall

@MainActor
struct LoopingVideoTests {
    private struct Entry { let time: Double, isShown: Bool }

    /// The first pictures that appear, in this order. The file stores them in the order in which they are decoded, so
    /// a few more have to be read.
    private func read(_ count: Int, of file: URL, fewer: Bool = false) async throws -> [Entry] {
        let video = try await LoopingVideo(file)
        defer { video.close() }
        video.showsFewerFrames = fewer
        let entries = try (0..<count + 16).map { _ in
            let sample = try video.next()
            video.prepareNextPass()
            return Entry(time: sample.presentationTimeStamp.seconds, isShown: sample.sampleAttachments[0][.doNotDisplay] as? Bool != true)
        }
        return Array(entries.sorted { $0.time < $1.time }.prefix(count))
    }

    @Test(arguments: [30, 24, 60] as [Int32]) func everyFrameHasItsPlaceForever(framesPerSecond: Int32) async throws {
        let clip = TestVideo(size: Clips.small.size, framesPerSecond: framesPerSecond, frameCount: 20)
        let file = try await Clips.url(for: clip)
        defer { try? FileManager.default.removeItem(at: file) }
        let entries = try await read(70, of: file)
        for (index, entry) in entries.enumerated() {
            #expect(abs(entry.time - Double(index) / Double(framesPerSecond)) < 0.0005 && entry.isShown, "Picture \(index) is at \(entry.time) s")
        }
    }

    /// Without this reserve, a busy Mac left out one picture in nine.
    @Test func everyPictureIsDecodedAheadOfTime() async throws {
        let file = try await Clips.url(for: Clips.small)
        defer { try? FileManager.default.removeItem(at: file) }
        let video = try await LoopingVideo(file)
        defer { video.close() }
        for _ in 0..<70 {
            let sample = try video.next()
            #expect((sample.presentationTimeStamp - sample.decodeTimeStamp).seconds > 0.4)
        }
    }

    @Test(arguments: [(30, 2), (24, 2), (60, 4), (15, 1)] as [(Int32, Int)])
    func reducedQualityLeavesFramesOutEvenly(framesPerSecond: Int32, step: Int) async throws {
        let clip = TestVideo(size: Clips.small.size, framesPerSecond: framesPerSecond, frameCount: 24)
        let file = try await Clips.url(for: clip)
        defer { try? FileManager.default.removeItem(at: file) }
        let entries = try await read(60, of: file, fewer: true)
        #expect(entries.enumerated().allSatisfy { $0.element.isShown == ($0.offset % 24).isMultiple(of: step) })
    }

    /// The first pictures of the trimmed part are needed to decode the rest, but must not be seen.
    @Test func aTrimmedVideoShowsOnlyItsPart() async throws {
        let original = try await Clips.url(for: TestVideo(size: Clips.small.size, frameCount: 90))
        let trimmed = original.deletingPathExtension().appendingPathExtension("trimmed.mov")
        defer { for file in [original, trimmed] { try? FileManager.default.removeItem(at: file) } }
        let export = try #require(AVAssetExportSession(asset: AVURLAsset(url: original), presetName: AVAssetExportPresetPassthrough))
        export.timeRange = CMTimeRange(start: CMTime(value: 20, timescale: 30), duration: CMTime(value: 30, timescale: 30))
        try await export.export(to: trimmed, as: .mov)

        let duration = try await AVURLAsset(url: trimmed).load(.duration).seconds
        let shown = try await read(120, of: trimmed).filter(\.isShown).map(\.time)
        #expect(shown.first == 0 && zip(shown, shown.dropFirst()).allSatisfy { abs($1 - $0 - 1.0 / 30) < 0.001 }, "\(shown.prefix(40))")
        #expect(abs(duration - 1) < 0.001)
    }

    @Test func anUprightVideoIsTurned() async throws {
        let original = try await Clips.url(for: Clips.small), upright = original.deletingPathExtension().appendingPathExtension("upright.mov")
        defer { for file in [original, upright] { try? FileManager.default.removeItem(at: file) } }
        try await Clips.turn(original, into: upright)
        let video = try await LoopingVideo(upright)
        defer { video.close() }
        let picture = try #require(try video.next().imageBuffer, "It is drawn, not only copied")
        #expect(CVPixelBufferGetWidth(picture) == 360 && CVPixelBufferGetHeight(picture) == 640)
        for _ in 0..<40 { _ = try video.next() }
    }

    @Test func aFileWithoutAPictureIsRefused() async throws {
        let sound = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: sound) }
        try TestVideo.writeTone(to: sound, seconds: 0.5)
        await #expect(throws: (any Error).self) { _ = try await LoopingVideo(sound) }
        await #expect(throws: (any Error).self) { _ = try await LoopingVideo(sound.appendingPathExtension("missing")) }
    }
}

extension Clips {
    /// The same pictures, marked as filmed upright.
    static func turn(_ file: URL, into result: URL) async throws {
        let composition = AVMutableComposition(), asset = AVURLAsset(url: file)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first), range = try await track.load(.timeRange)
        let copy = try #require(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try copy.insertTimeRange(range, of: track, at: .zero)
        copy.preferredTransform = CGAffineTransform(rotationAngle: .pi / 2)
        let export = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        try await export.export(to: result, as: .mov)
    }
}
