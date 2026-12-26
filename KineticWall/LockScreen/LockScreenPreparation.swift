import AVFoundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

/// Makes wallpapers ready for the Lock Screen: a still picture for each, and a copy of each video.
///
/// The extension can't read the library. On the same disk, a copy takes no extra space.
nonisolated struct LockScreenPreparation: Sendable {
    let folder: LockScreenFolder
    /// In pixels. A scene is drawn in this size.
    let displaySize: CGSize

    /// More would not be visible on any Mac's built-in display, and would only take time to load.
    private static let longestSide = 3840.0

    @concurrent
    func prepare(_ wish: LockScreenWish) async throws -> LockScreenContent {
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        var items: [URL: LockScreenContent.Item] = [:], problem: (any Error)?
        for file in Set(wish.wallpapers.own.values).union([wish.wallpapers.shared].compactMap(\.self)) {
            try Task.checkCancellation()
            do {
                items[file] = try await item(for: file)
            } catch {
                try Task.checkCancellation()
                Logger.lockScreen.error("Can't prepare \(file.lastPathComponent, privacy: .private): \(error)")
                problem = error
            }
        }
        // One wallpaper that is missing should not take the others away.
        if items.isEmpty, let problem { throw problem }
        return LockScreenContent(
            shared: wish.wallpapers.shared.flatMap { items[$0] },
            displays: Dictionary(uniqueKeysWithValues: wish.wallpapers.own.compactMap { display, file in
                items[file].map { (display.rawValue, $0) }
            }),
            isPausedByUser: wish.isPausedByUser, onBattery: wish.onBattery,
            playsDespiteReducedMotion: wish.playsDespiteReducedMotion
        )
    }

    /// Deletes what the list no longer mentions.
    func removeUnused(keeping content: LockScreenContent) {
        let used = Set(content.items.flatMap { [$0.still, $0.video].compactMap(\.self) } + [LockScreenFolder.listName])
        let files = try? FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
        for name in files ?? [] where !used.contains(name) { try? FileManager.default.removeItem(at: folder.file(name)) }
    }

    private func item(for file: URL) async throws -> LockScreenContent.Item {
        // In the library, each wallpaper has a folder of its own that is named after its identifier. Its file
        // never changes, so what is already prepared can stay.
        let id = file.deletingLastPathComponent().lastPathComponent
        if WallpaperScene.isScene(fileName: file.lastPathComponent) {
            let still = "\(id)-\(Int(displaySize.width))x\(Int(displaySize.height)).heic"
            try await makeOnce(still) { try Self.write(try await picture(ofScene: file), to: $0) }
            return .init(still: still)
        }
        let still = "\(id).heic", video = "\(id).\(file.pathExtension.lowercased())"
        try await makeOnce(still) { try Self.write(try await Self.firstPicture(of: file), to: $0) }
        try await makeOnce(video) { try FileManager.default.copyItem(at: file, to: $0) }
        return .init(still: still, video: video)
    }

    /// Makes a file under another name first, so that the extension never finds half of it.
    private func makeOnce(_ name: String, _ make: (URL) async throws -> Void) async throws {
        let file = folder.file(name)
        guard !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        let unfinished = folder.file("unfinished-\(UUID().uuidString).\(file.pathExtension)")
        do {
            try await make(unfinished)
            try FileManager.default.moveItem(at: unfinished, to: file)
        } catch {
            try? FileManager.default.removeItem(at: unfinished)
            throw error
        }
    }

    /// The video begins with it, so the change from the still picture to the video can't be seen.
    private static func firstPicture(of file: URL) async throws -> CGImage {
        try await VideoFile.reading(file) { video, _ in
            let generator = AVAssetImageGenerator(asset: video)
            generator.appliesPreferredTrackTransform = true
            generator.dynamicRangePolicy = .forceSDR
            generator.maximumSize = CGSize(width: longestSide, height: longestSide)
            generator.requestedTimeToleranceBefore = .zero
            return try await generator.image(at: .zero).image
        }
    }

    private func picture(ofScene file: URL) async throws -> CGImage {
        guard let graphics = SceneGraphics.shared else { throw SceneGraphics.Problem.unavailable }
        let size = SIMD2(Float(displaySize.width), Float(displaySize.height))
        return try await graphics.picture(of: WallpaperScene(fileName: file.lastPathComponent), at: SceneMoment(size: size))
    }

    private static func write(_ picture: CGImage, to file: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(target, picture, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    }
}
