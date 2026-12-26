import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// The small pictures of the wallpapers in the library.
///
/// They are kept in the cache folder and, for quick scrolling, in memory. A missing one is made again.
final class Thumbnails {
    /// Enough for the widest tile in the grid on a Retina display.
    nonisolated private static let longestSide = 640.0

    private final class Entry {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let folder: LibraryFolder
    private let memory = NSCache<NSUUID, Entry>()
    /// Making a thumbnail means decoding video. Too many at once would slow down everything else.
    private let limiter = Limiter(4)
    private var preparation: Task<Void, Never>?

    init(folder: LibraryFolder) {
        self.folder = folder
        // About 130 pictures, a few screens full.
        memory.totalCostLimit = 120_000_000
    }

    /// The picture if it can be shown without waiting.
    func imageInMemory(of id: UUID) -> CGImage? {
        memory.object(forKey: id as NSUUID)?.image
    }

    /// Returns nil if the file can't be read, or if the task was cancelled while waiting for its turn.
    func image(of id: UUID, from file: URL) async -> CGImage? {
        if let image = imageInMemory(of: id) { return image }
        let thumbnail = folder.thumbnail(of: id)
        var image = await Self.read(thumbnail)
        if image == nil {
            await limiter.enter()
            if !Task.isCancelled, let picture = try? await Self.make(from: file) {
                Self.save(picture, to: thumbnail)
                image = picture
            }
            await limiter.leave()
        }
        guard let image else { return nil }
        memory.setObject(Entry(image), forKey: id as NSUUID, cost: image.bytesPerRow * image.height)
        return image
    }

    /// Loads pictures one after the other, so that they are in memory when they are needed.
    /// Replaces the pictures that were asked for before.
    func prepare(_ upcoming: [(id: UUID, file: URL)]) {
        preparation?.cancel()
        preparation = Task {
            for (id, file) in upcoming {
                guard !Task.isCancelled else { return }
                _ = await image(of: id, from: file)
            }
        }
    }

    func remove(_ id: UUID) {
        memory.removeObject(forKey: id as NSUUID)
        try? FileManager.default.removeItem(at: folder.thumbnail(of: id))
    }

    /// Frees the memory. The files stay.
    func removeFromMemory() {
        preparation?.cancel()
        memory.removeAllObjects()
    }

    func removeAll() throws {
        removeFromMemory()
        try FileManager.default.removeItem(at: folder.thumbnails)
        try folder.create()
    }

    /// Draws a scene, or takes a picture from a video: where the user wanted it, or else a little after the
    /// start, because many videos fade in from black.
    @concurrent
    nonisolated static func make(from file: URL) async throws -> CGImage {
        if WallpaperScene.isScene(fileName: file.lastPathComponent) {
            guard let graphics = SceneGraphics.shared else { throw SceneGraphics.Problem.unavailable }
            let size = SIMD2(Float(longestSide), Float(longestSide) * 9 / 16)
            return try await graphics.picture(of: WallpaperScene(fileName: file.lastPathComponent), at: SceneMoment(size: size))
        }
        let asset = AVURLAsset(url: file)
        let duration = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longestSide, height: longestSide)
        let chosen = try await WallpaperMetadata.thumbnailTime(of: asset)
        if chosen != nil {
            // Otherwise it may take a neighboring frame that is quicker to get.
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
        }
        let time = CMTime(seconds: min(chosen ?? usualTime(for: duration), duration), preferredTimescale: 90_000)
        return try await generator.image(at: time).image
    }

    /// The moment to show if the user hasn't chosen one. All times are in seconds.
    nonisolated static func usualTime(for duration: Double) -> Double { min(duration * 0.1, 3) }

    /// If this fails, the picture is only made again next time.
    nonisolated static func save(_ image: CGImage, to file: URL) {
        let type = UTType.jpeg.identifier as CFString
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, type, 1, nil) else { return }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        CGImageDestinationFinalize(destination)
    }

    @concurrent
    nonisolated private static func read(_ file: URL) async -> CGImage? {
        // While scrolling quickly, many tiles are gone before it is their turn.
        guard !Task.isCancelled, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        // Decodes the picture here, not on the main thread when it is first drawn.
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }
}

/// Lets only a few tasks work at the same time.
actor Limiter {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ limit: Int) { free = limit }

    func enter() async {
        if free > 0 {
            free -= 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    /// The latest request goes first. While scrolling, it is the one the user is looking at.
    func leave() {
        if let next = waiting.popLast() { next.resume() } else { free += 1 }
    }
}
