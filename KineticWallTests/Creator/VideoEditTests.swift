import CoreMedia
import Testing
@testable import KineticWall

struct VideoEditCropTests {
    private let ultraHD = CGSize(width: 3840, height: 2160)
    private var edit = VideoEdit(start: 0, end: 10)

    @Test func withoutAShapeTheWholePictureIsUsed() {
        #expect(edit.crop(of: ultraHD) == CGRect(x: 0, y: 0, width: 3840, height: 2160))
        #expect(edit.outputSize(of: ultraHD) == ultraHD)
    }

    @Test(arguments: [
        (16.0 / 10, CGRect(x: 192, y: 0, width: 3456, height: 2160)),
        (21.0 / 9, CGRect(x: 0, y: 258, width: 3840, height: 1644)),
        (9.0 / 16, CGRect(x: 1312, y: 0, width: 1214, height: 2160)),
    ])
    mutating func aShapeUsesAsMuchAsPossible(ratio: Double, expected: CGRect) {
        edit.aspectRatio = ratio
        #expect(edit.crop(of: ultraHD) == expected)
    }

    @Test mutating func zoomingKeepsTheMiddleAndTheShape() {
        edit.aspectRatio = 16 / 10
        edit.zoom = 2
        let crop = edit.crop(of: ultraHD)
        #expect(crop == CGRect(x: 1056, y: 540, width: 1728, height: 1080))
        #expect(abs(crop.width / crop.height - 1.6) < 0.002)
    }

    @Test mutating func movingStopsAtTheEdges() {
        edit.zoom = 2
        edit.move(by: CGSize(width: 0.1, height: -0.1), in: ultraHD)
        #expect(edit.crop(of: ultraHD).origin == CGPoint(x: 1344, y: 324))
        edit.move(by: CGSize(width: 5, height: -5), in: ultraHD)
        #expect(edit.crop(of: ultraHD) == CGRect(x: 1920, y: 0, width: 1920, height: 1080))
        // It comes back at once, without having to make up for the way too far.
        edit.move(by: CGSize(width: -0.1, height: 0.1), in: ultraHD)
        #expect(edit.crop(of: ultraHD).origin == CGPoint(x: 1536, y: 216))
    }

    /// Whatever the user does, the crop has to stay inside of the picture.
    @Test mutating func theCropIsAlwaysInsideAndEven() {
        var random = SeededRandom(state: 7)
        for _ in 0..<3000 {
            let size = CGSize(width: Double(Int.random(in: 200...8000, using: &random)), height: Double(Int.random(in: 200...5000, using: &random)))
            edit.aspectRatio = Bool.random(using: &random) ? nil : Double.random(in: 0.4...3.6, using: &random)
            edit.zoom = Double.random(in: 1...8, using: &random)
            edit.center = CGPoint(x: Double.random(in: -1...2, using: &random), y: Double.random(in: -1...2, using: &random))
            edit.limit = VideoEdit.SizeLimit.allCases.randomElement(using: &random)!
            let crop = edit.crop(of: size), output = edit.outputSize(of: size)
            #expect(CGRect(origin: .zero, size: size).contains(crop), "\(crop) in \(size)")
            #expect([crop.minX, crop.minY, crop.width, crop.height, output.width, output.height].allSatisfy { $0.truncatingRemainder(dividingBy: 2) == 0 })
            #expect(output.width <= crop.width && output.height <= crop.height && output.width >= 2 && output.height >= 2)
            #expect(max(output.width, output.height) <= edit.limit.sides.long && min(output.width, output.height) <= edit.limit.sides.short)
        }
    }

    @Test mutating func theSizeIsLimitedButNeverEnlarged() {
        #expect(edit.outputSize(of: CGSize(width: 7680, height: 4320)) == ultraHD)
        #expect(edit.outputSize(of: CGSize(width: 2160, height: 3840)) == CGSize(width: 2160, height: 3840), "Upright 4K")
        #expect(edit.outputSize(of: CGSize(width: 1280, height: 720)) == CGSize(width: 1280, height: 720))
        edit.limit = .fullHD
        #expect(edit.outputSize(of: ultraHD) == CGSize(width: 1920, height: 1080))
        edit.zoom = 4
        #expect(edit.outputSize(of: ultraHD) == CGSize(width: 960, height: 540))
        #expect(edit.largestZoom(of: ultraHD) == 4)
        #expect(edit.largestZoom(of: CGSize(width: 640, height: 360)) == 1)
    }

    @Test mutating func anotherShapeLimitsTheZoom() {
        edit.zoom = 4
        edit.setShape(1, in: ultraHD)
        #expect(edit.aspectRatio == 1 && edit.zoom == 2.25, "2160 pixels are 2.25 times 960")
        edit.setShape(nil, in: ultraHD)
        #expect(edit.aspectRatio == nil && edit.zoom == 2.25)
    }
}

struct VideoEditTimingTests {
    private let thirty = CMTime(value: 1, timescale: 30)

    private func timing(_ start: Double, _ end: Double, speed: Double = 1, crossfade: Double = 0, rate: CMTime? = nil, total: Double = 20) -> VideoEdit.Timing {
        VideoEdit(start: start, end: end, speed: speed, crossfade: crossfade).timing(frameDuration: rate ?? thirty, total: total)
    }

    @Test func trimmingUsesWholeFrames() {
        let cut = timing(2, 5.01)
        #expect(cut == VideoEdit.Timing(frames: 90, fadeFrames: 0, frameDuration: thirty, firstFrame: 60, step: 1))
        #expect(cut.duration == CMTime(value: 3, timescale: 1))
    }

    /// Slower and faster, but never more frames than the original has.
    @Test(arguments: [(0.25, 7.5, 1.0), (0.5, 15, 1), (0.75, 22.5, 1), (1, 30, 1), (1.5, 30, 1.5), (2, 30, 2), (4, 30, 4)])
    func speedChangesLengthAndFrames(speed: Double, framesPerSecond: Double, step: Double) {
        let cut = timing(0, 12, speed: speed)
        #expect(abs(1 / cut.frameDuration.seconds - framesPerSecond) < 0.001)
        #expect(cut.step == step)
        #expect(abs(cut.duration.seconds - 12 / speed) < 0.05)
    }

    @Test(arguments: [(120, 1.0, 60.0, 2.0), (240, 1, 60, 4), (240, 0.25, 60, 1), (120, 0.25, 30, 1), (60, 1, 60, 1), (60, 0.5, 30, 1), (100, 1, 50, 2)] as [(Int32, Double, Double, Double)])
    func fastOriginalsAreLimitedToSixtyFrames(rate: Int32, speed: Double, framesPerSecond: Double, step: Double) {
        let cut = timing(0, 4, speed: speed, rate: CMTime(value: 1, timescale: rate))
        #expect(abs(1 / cut.frameDuration.seconds - framesPerSecond) < 0.001)
        #expect(cut.step == step)
    }

    /// 23.976 and 29.97 frames per second have to stay exact, or a frame would be missing now and then.
    @Test(arguments: [CMTime(value: 1001, timescale: 24000), CMTime(value: 1001, timescale: 30000), CMTime(value: 1001, timescale: 60000)])
    func oddFrameRatesStayExact(rate: CMTime) {
        let cut = timing(0, 20, rate: rate)
        #expect(cut.frameDuration == rate)
        #expect(cut.duration == CMTimeMultiply(rate, multiplier: Int32(cut.frames)))
    }

    @Test func theCrossfadeOverlapsEndAndBeginning() {
        let cut = timing(0, 10, crossfade: 1)
        #expect(cut.frames == 270 && cut.fadeFrames == 30)
        #expect(timing(0, 2, crossfade: 5).fadeFrames == 30, "At most half of it")
        #expect(timing(0, 2, crossfade: 5).frames == 30)
        #expect(timing(0, 10, speed: 2, crossfade: 1).fadeFrames == 30, "Measured in the wallpaper, not in the original")
    }

    @Test func nothingGoesPastTheEndOfTheOriginal() {
        for speed in VideoEdit.speeds {
            for crossfade in [0, 0.7, 3] {
                let cut = timing(19.3, 25, speed: speed, crossfade: crossfade)
                let last = Double(cut.firstFrame) + Double(cut.frames + cut.fadeFrames - 1) * cut.step
                #expect(last < 600 && cut.frames >= 1, "Speed \(speed)")
            }
        }
        let tiny = timing(30, 40)
        #expect(tiny.firstFrame == 599 && tiny.frames == 1)
    }

    @Test func startAndEndKeepTheirDistance() {
        var edit = VideoEdit(start: 2, end: 6)
        edit.setStart(9)
        #expect(edit.start == 5.5)
        edit.setStart(-3)
        #expect(edit.start == 0)
        edit.setEnd(0.1, total: 8)
        #expect(edit.end == 0.5)
        edit.setEnd(100, total: 8)
        #expect(edit.end == 8)
        edit.speed = 4
        edit.setStart(7.9)
        #expect(edit.start == 6, "Half a second of the wallpaper")
        #expect(edit.length == 0.5)
    }

    @Test func movingBothKeepsTheLength() {
        var edit = VideoEdit(start: 2, end: 6)
        edit.move(toStart: 3.5, total: 8)
        #expect(edit.start == 3.5 && edit.end == 7.5)
        edit.move(toStart: 90, total: 8)
        #expect(edit.start == 4 && edit.end == 8)
        edit.move(toStart: -90, total: 8)
        #expect(edit.start == 0 && edit.end == 4)
    }

    @Test func aHigherSpeedUsesMoreOfTheOriginal() {
        var edit = VideoEdit(start: 3, end: 3.5)
        edit.setSpeed(2, total: 8)
        #expect(edit.start == 3 && edit.end == 4 && edit.length == 0.5)
        edit = VideoEdit(start: 7, end: 8)
        edit.setSpeed(4, total: 8)
        #expect(edit.start == 6 && edit.end == 8, "There is nothing after the end")
        edit.setSpeed(1, total: 8)
        #expect(edit.start == 6 && edit.end == 8)
    }

    /// Less than half a second is all that a very short video has, but the bounds still hold.
    @Test func aShortOriginalIsUsedAsAWhole() {
        var edit = VideoEdit(start: 0, end: 1)
        edit.setSpeed(4, total: 1)
        edit.setStart(0.7)
        edit.setEnd(0.2, total: 1)
        #expect(edit.start == 0 && edit.end == 1 && edit.length == 0.25)
    }
}
