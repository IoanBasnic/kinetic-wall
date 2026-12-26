import CoreMedia
import Foundation

/// How a wallpaper is cut out of a video: which part of its time, which part of its picture, and how it repeats.
///
/// Pure arithmetic. `EditedVideo` turns it into pictures.
nonisolated struct VideoEdit: Equatable, Sendable {
    /// The first moment that is used, in seconds of the original.
    var start: Double
    /// The loop point: here the wallpaper starts over.
    var end: Double
    var speed = 1.0
    /// How long the end fades into the beginning, in seconds of the wallpaper. With 0 it simply starts over.
    var crossfade = 0.0

    /// The width of the wallpaper divided by its height. Nil keeps the shape of the original.
    var aspectRatio: Double?
    /// 1 shows as much as the shape allows.
    var zoom = 1.0
    /// The middle of the part that is used. 0 is the left or upper edge of the original, 1 the opposite one.
    var center = CGPoint(x: 0.5, y: 0.5)
    /// The largest size to export. Smaller originals are never enlarged.
    var limit = SizeLimit.ultraHD

    enum SizeLimit: CaseIterable, Sendable {
        case ultraHD, quadHD, fullHD

        /// The longer and the shorter side in pixels.
        var sides: (long: Double, short: Double) {
            switch self {
            case .ultraHD: (3840, 2160)
            case .quadHD: (2560, 1440)
            case .fullHD: (1920, 1080)
            }
        }
    }

    static let speeds = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4]
    static let shortestLength = 0.5
    static let longestCrossfade = 5.0
}

// MARK: - Picture

nonisolated extension VideoEdit {
    /// The part of the picture that is used, in pixels of the original from the top left. Whole and even
    /// numbers, so that nothing has to be redrawn between pixels if the size stays the same.
    func crop(of size: CGSize) -> CGRect {
        let largest = largestCrop(of: size)
        func even(_ value: Double) -> Double { (value / 2 + 0.001).rounded(.down) * 2 }
        let width = max(even(largest.width / zoom), 2), height = max(even(largest.height / zoom), 2)
        func origin(_ middle: Double, _ length: Double, in total: Double) -> Double {
            max(0, min(even(middle * total - length / 2), even(total - length)))
        }
        return CGRect(
            x: origin(center.x, width, in: size.width), y: origin(center.y, height, in: size.height),
            width: width, height: height
        )
    }

    /// The size of the wallpaper in pixels.
    func outputSize(of size: CGSize) -> CGSize {
        let crop = crop(of: size).size, sides = limit.sides
        let scale = min(1, sides.long / max(crop.width, crop.height), sides.short / min(crop.width, crop.height))
        guard scale < 1 else { return crop }
        return CGSize(width: (crop.width * scale / 2).rounded() * 2, height: (crop.height * scale / 2).rounded() * 2)
    }

    /// How far the user can zoom in before the picture gets too coarse for a wallpaper.
    func largestZoom(of size: CGSize) -> Double {
        max(1, min(largestCrop(of: size).width / 960, 8))
    }

    /// Changes the shape. A narrow part of the picture can't be enlarged as much as a wide one.
    mutating func setShape(_ ratio: Double?, in size: CGSize) {
        aspectRatio = ratio
        zoom = min(zoom, largestZoom(of: size))
    }

    /// Moves the part that is used, by a share of the original's width and height. Stops at its edges.
    mutating func move(by offset: CGSize, in size: CGSize) {
        let crop = crop(of: size)
        func moved(_ middle: Double, by offset: Double, half: Double) -> Double { min(max(middle + offset, half), 1 - half) }
        center = CGPoint(
            x: moved(crop.midX / size.width, by: offset.width, half: crop.width / size.width / 2),
            y: moved(crop.midY / size.height, by: offset.height, half: crop.height / size.height / 2)
        )
    }

    private func largestCrop(of size: CGSize) -> CGSize {
        let ratio = aspectRatio ?? size.width / size.height
        let width = min(size.width, size.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }
}

// MARK: - Time

nonisolated extension VideoEdit {
    /// The wallpaper in whole frames. Otherwise the loop would be a fraction of a frame too short or too long,
    /// and stutter each time it starts over.
    struct Timing: Equatable, Sendable {
        /// The frames of the wallpaper.
        let frames: Int
        /// How many of them show the end and the beginning at the same time.
        let fadeFrames: Int
        /// How long each one is visible.
        let frameDuration: CMTime
        /// The first frame of the original that is used.
        let firstFrame: Int
        /// How far each frame is ahead of the one before, in frames of the original.
        let step: Double

        var duration: CMTime { CMTimeMultiply(frameDuration, multiplier: Int32(frames)) }
        var framesPerSecond: Double { 1 / frameDuration.seconds }
    }

    /// Drawing frames costs the most power, and more than this can't be told apart.
    private static let mostFramesPerSecond = 60.0

    /// - Parameters:
    ///   - frameDuration: How long the original shows a frame.
    ///   - total: The length of the original in seconds.
    func timing(frameDuration: CMTime, total: Double) -> Timing {
        let original = frameDuration.seconds, available = max(Int((total / original).rounded()), 1)
        // Slowed down, the original has fewer frames for each second. Sped up, some are left out. More than
        // it has would only show the same picture twice.
        let slowed = min(speed, 1)
        let halvings = max(1, (slowed / original / Self.mostFramesPerSecond - 0.01).rounded(.up))
        let step = speed / slowed * halvings
        let duration = CMTimeMultiplyByFloat64(frameDuration, multiplier: halvings / slowed)

        let firstFrame = min(max(Int((start / original).rounded()), 0), available - 1)
        let lastFrame = min(max(Int((end / original).rounded()), firstFrame + 1), available)
        let all = max(Int((Double(lastFrame - firstFrame) / step).rounded(.down)), 1)
        let fade = min(max(Int((crossfade / duration.seconds).rounded()), 0), all / 2)
        return Timing(
            frames: all - fade, fadeFrames: fade, frameDuration: duration, firstFrame: firstFrame, step: step
        )
    }

    /// The length of the wallpaper in seconds.
    var length: Double { (end - start) / speed - usableCrossfade }

    /// A fade can't be longer than half of what there is.
    var usableCrossfade: Double { min(crossfade, (end - start) / speed / 2) }

    /// Moves the start, and keeps a sensible distance to the end.
    mutating func setStart(_ new: Double) { start = max(0, min(new, end - shortestCut)) }

    /// - Parameter total: The length of the original in seconds.
    mutating func setEnd(_ new: Double, total: Double) { end = min(total, max(new, start + shortestCut)) }

    /// Moves both at once, so that the length stays the same.
    mutating func move(toStart new: Double, total: Double) {
        let length = end - start
        start = max(0, min(new, total - length))
        end = start + length
    }

    /// Changes the speed, and uses more of the original if the wallpaper would get too short.
    mutating func setSpeed(_ new: Double, total: Double) {
        speed = new
        setEnd(end, total: total)
        setStart(start)
    }

    private var shortestCut: Double { Self.shortestLength * speed }
}
