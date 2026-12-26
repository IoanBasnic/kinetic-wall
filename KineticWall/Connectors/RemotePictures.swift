import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// The small pictures of wallpapers that are not on this Mac. They are only kept in memory.
final class RemotePictures {
    /// As large as the pictures of the library.
    nonisolated private static let longestSide = 640

    private final class Entry {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    /// Ready to be drawn. Enough for a few screens.
    private let memory = NSCache<NSString, Entry>()
    /// About 25 times smaller, but they have to be decoded again. So scrolling back doesn't load anything twice.
    private let compressed = NSCache<NSString, NSData>()
    /// The latest one goes first. While scrolling, it is the one that the user is looking at.
    private let limiter = Limiter(4)
    /// What is being loaded right now. Whoever wants the same picture waits for the same load.
    private var loads: [String: Task<CGImage?, Never>] = [:]
    /// What will be needed next.
    private var upcoming: [RemoteWallpaper] = []
    private var isPreparing = false
    private let connect: () async throws -> any Connector

    /// - Parameter limit: How many bytes the pictures may take that are ready to be drawn.
    init(limit: Int = 60_000_000, connect: @escaping () async throws -> any Connector) {
        self.connect = connect
        memory.totalCostLimit = limit
        compressed.totalCostLimit = 40_000_000
    }

    /// The picture if it can be shown without waiting.
    func imageInMemory(of wallpaper: RemoteWallpaper) -> CGImage? { memory.object(forKey: wallpaper.id as NSString)?.image }

    /// Nil if there is none, or if the task was cancelled before it was its turn.
    func image(of wallpaper: RemoteWallpaper) async -> CGImage? {
        if let image = imageInMemory(of: wallpaper) { return image }
        if let load = loads[wallpaper.id] { return await load.value }
        guard compressed.object(forKey: wallpaper.id as NSString) == nil else { return await loadOnce(wallpaper) }
        await limiter.enter()
        // While scrolling quickly, many tiles are gone before it is their turn.
        let image = Task.isCancelled ? nil : await loadOnce(wallpaper)
        await limiter.leave()
        return image
    }

    private func loadOnce(_ wallpaper: RemoteWallpaper) async -> CGImage? {
        let id = wallpaper.id
        if let image = imageInMemory(of: wallpaper) { return image }
        if let load = loads[id] { return await load.value }
        // Goes on when the tile that asked for it is gone. The next one gets it at once.
        let load = Task { () -> CGImage? in
            var image: CGImage?
            if let data = compressed.object(forKey: id as NSString) {
                image = await Self.decode(data as Data)
            } else if let connector = try? await connect(), let (loaded, data) = try? await Self.load(wallpaper, from: connector) {
                image = loaded
                compressed.setObject(data as NSData, forKey: id as NSString, cost: data.count)
            }
            if let image { memory.setObject(Entry(image), forKey: id as NSString, cost: image.bytesPerRow * image.height) }
            return image
        }
        loads[id] = load
        let image = await load.value
        loads[id] = nil
        return image
    }

    /// Loads pictures that are about to scroll into view, one after the other. Replaces those that were asked for before.
    ///
    /// Leaves out videos without a picture. Reading from each of them would take much more data.
    func prepare(_ upcoming: [RemoteWallpaper]) {
        self.upcoming = upcoming.filter { $0.picture != nil && imageInMemory(of: $0) == nil }
        guard !isPreparing, !self.upcoming.isEmpty else { return }
        isPreparing = true
        Task {
            while !self.upcoming.isEmpty { _ = await image(of: self.upcoming.removeFirst()) }
            isPreparing = false
        }
    }

    @concurrent
    nonisolated private static func load(_ wallpaper: RemoteWallpaper, from connector: any Connector) async throws -> (CGImage, Data)? {
        guard let image = try await picture(of: wallpaper, from: connector), let data = compress(image) else { return nil }
        return (image, data)
    }

    nonisolated private static func picture(of wallpaper: RemoteWallpaper, from connector: any Connector) async throws -> CGImage? {
        if let picture = wallpaper.picture {
            let (data, response) = try await connector.web.load(connector.request(for: picture))
            guard response.isSuccess else { throw WebProblem.status(of: response.statusCode) }
            return small(data)
        }
        // Loads only the part of the video that has its first picture.
        guard let video = try await connector.preview(of: wallpaper) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longestSide, height: longestSide)
        return try await generator.image(at: .zero).image
    }

    @concurrent
    nonisolated private static func decode(_ data: Data) async -> CGImage? { small(data) }

    nonisolated static func compress(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Reads a picture of any size without ever having all of it in memory.
    nonisolated static func small(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
