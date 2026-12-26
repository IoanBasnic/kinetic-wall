import AVFoundation
import Testing
@testable import KineticWall

struct VideoFileTests {
    private let folder = FileManager.default.temporaryDirectory
        .appending(path: "VideoFileTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// Runs `body` with a folder that is deleted afterwards.
    private func withFolder(_ body: (URL) async throws -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    @Test func leavesOutSoundThatWouldDelayTheLoop() async throws {
        try await withFolder { folder in
            var clip = Clips.small
            clip.soundDuration = clip.duration + 0.5
            let url = folder.appending(path: "clip.mov")
            try await clip.write(to: url)
            #expect(try await AVURLAsset(url: url).load(.tracks).count == 2)

            let picture: AVAsset = try await VideoFile.loop(of: url).picture
            let tracks = try await picture.load(.tracks)
            #expect(tracks.map(\.mediaType) == [.video])
        }
    }

    @Test func repeatsTheClipWithoutGaps() async throws {
        try await withFolder { folder in
            let url = folder.appending(path: "clip.mov")
            try await Clips.small.write(to: url)

            let picture: AVAsset = try await VideoFile.loop(of: url).picture
            let duration = try await picture.load(.duration)
            #expect(duration == CMTime(value: 600, timescale: 1))
            let tracks = try await picture.loadTracks(withMediaType: .video)
            let segments = try await #require(tracks.first).load(.segments)
            #expect(segments.count == 600)
            #expect(segments.allSatisfy { !$0.isEmpty && $0.timeMapping.source.duration.seconds == Clips.small.duration })
            #expect(zip(segments, segments.dropFirst()).allSatisfy { $0.timeMapping.target.end == $1.timeMapping.target.start })
        }
    }

    /// Frames per second of the clip, and how long each frame stays in reduced quality.
    @Test(arguments: [(24, 2.0 / 24), (30, 2.0 / 30), (50, 4.0 / 50), (60, 4.0 / 60)] as [(Int32, Double)])
    func reducedQualityShowsEveryFewFrames(frameRate: Int32, frameDuration: Double) async throws {
        try await withFolder { folder in
            let url = folder.appending(path: "clip.mov")
            try await TestVideo(size: Clips.small.size, framesPerSecond: frameRate, frameCount: Int(frameRate)).write(to: url)
            let loop = try await VideoFile.loop(of: url)
            let picture: AVAsset = loop.picture, fewerFrames = try #require(loop.fewerFrames)
            #expect(abs(fewerFrames.frameDuration.seconds - frameDuration) < 0.0001)
            #expect(fewerFrames.instructions.count == 1, "More of them only take up memory")
            let timeline = try await CMTimeRange(start: .zero, duration: picture.load(.duration))
            #expect(fewerFrames.instructions.first?.timeRange == timeline)
            let tracks = try await picture.loadTracks(withMediaType: .video)
            let isValid = fewerFrames.isValid(for: tracks, assetDuration: timeline.duration, timeRange: timeline, validationDelegate: nil)
            #expect(isValid)
        }
    }

    @Test func aVideoWithFewFramesIsNotReduced() async throws {
        try await withFolder { folder in
            let url = folder.appending(path: "clip.mov")
            try await TestVideo(size: Clips.small.size, framesPerSecond: 15, frameCount: 15).write(to: url)
            #expect(try await VideoFile.loop(of: url).fewerFrames == nil)
        }
    }

    @Test func keepsTheOrientationOfTheVideo() async throws {
        try await withFolder { folder in
            let plain = folder.appending(path: "plain.mov"), upright = folder.appending(path: "upright.mov")
            try await Clips.small.write(to: plain)
            let quarterTurn = CGAffineTransform(rotationAngle: .pi / 2)
            let source = AVURLAsset(url: plain)
            let turned = AVMutableComposition()
            let track = try #require(try await source.loadTracks(withMediaType: .video).first)
            let copy = try #require(turned.addMutableTrack(withMediaType: .video, preferredTrackID: 1))
            try await copy.insertTimeRange(track.load(.timeRange), of: track, at: .zero)
            copy.preferredTransform = quarterTurn
            let export = try #require(AVAssetExportSession(asset: turned, presetName: AVAssetExportPresetPassthrough))
            try await export.export(to: upright, as: .mov)

            let loop = try await VideoFile.loop(of: upright)
            let picture: AVAsset = loop.picture
            let results = try await picture.loadTracks(withMediaType: .video)
            let transform = try await #require(results.first).load(.preferredTransform)
            #expect(abs(transform.b - 1) < 0.001 && abs(transform.a) < 0.001)
            #expect(loop.fewerFrames?.renderSize == CGSize(width: 360, height: 640))
        }
    }

    @Test func explainsWhatIsWrongWithAFile() async throws {
        try await withFolder { folder in
            let missing = folder.appending(path: "missing.mov")
            await #expect(throws: VideoFile.Problem.missing(file: "missing.mov")) {
                try await VideoFile.loop(of: missing)
            }

            let text = folder.appending(path: "text.mov")
            try Data("not a video".utf8).write(to: text)
            await #expect(throws: VideoFile.Problem.unreadable(file: "text.mov")) {
                try await VideoFile.loop(of: text)
            }

            let whole = folder.appending(path: "whole.mov"), half = folder.appending(path: "half.mov")
            try await Clips.small.write(to: whole)
            let data = try Data(contentsOf: whole)
            try data.prefix(data.count / 2).write(to: half)
            await #expect(throws: VideoFile.Problem.unreadable(file: "half.mov")) {
                try await VideoFile.loop(of: half)
            }

            let sound = folder.appending(path: "sound.m4a")
            try TestVideo.writeTone(to: sound, seconds: 0.5)
            await #expect(throws: VideoFile.Problem.noPicture(file: "sound.m4a")) {
                try await VideoFile.loop(of: sound)
            }
        }
    }

    @Test(arguments: [
        VideoFile.Problem.missing(file: "clip.mov"), .unreadable(file: "clip.mov"), .noPicture(file: "clip.mov"),
    ])
    func messagesNameTheFile(problem: VideoFile.Problem) {
        #expect(problem.localizedDescription.contains("“clip.mov”"))
    }
}
