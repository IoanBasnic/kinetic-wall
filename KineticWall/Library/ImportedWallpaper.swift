import CoreGraphics
import Foundation

/// Where a wallpaper was downloaded.
nonisolated struct WallpaperOrigin: Equatable, Sendable {
    /// Tells whether two downloads are the same video. It isn't always an address that people can open.
    let source: URL
    /// The name of the connector, for example "NASA".
    let name: String
    /// Where people can read more about it.
    let page: URL?
}

/// A video or scene that was put into the library folder, with everything the app found out about it.
nonisolated struct ImportedWallpaper: Sendable {
    let id: UUID
    var title: String
    var creator: String
    var style: WallpaperStyle?
    var mood: Mood?
    let fileName: String
    let fileSize: Int
    /// The size, duration and frame rate of a video. A scene has none of them, so they are 0.
    var width = 0
    var height = 0
    var duration = 0.0
    var frameRate = 0.0
    let color: DominantColor
    /// Set for a download.
    var origin: WallpaperOrigin?

    /// Copies a video into the library folder and makes its thumbnail.
    ///
    /// - Throws: An error with a message for the user. The library folder stays as it was in that case.
    @concurrent
    static func adding(_ file: URL, to folder: LibraryFolder) async throws -> ImportedWallpaper {
        // Copying a link would copy only the link, not the video.
        let original = file.resolvingSymlinksInPath()
        // Fails if the file can't be used, before copying what may be several gigabytes.
        _ = try await VideoFile.details(of: original)
        return try await adding(to: folder, title: title(for: file)) { temporary in
            let files = FileManager.default
            let copy = temporary.appending(path: original.lastPathComponent, directoryHint: .notDirectory)
            // On the same disk the copy shares its data with the original and takes no extra space.
            try files.copyItem(at: original, to: copy)
            // The copy of a locked file is locked as well, and could never be deleted.
            try files.setAttributes([.immutable: false], ofItemAtPath: copy.path(percentEncoded: false))
            return copy
        }
    }

    /// Moves a downloaded video into the library folder and makes its thumbnail.
    ///
    /// - Parameter name: What the file will be called.
    @concurrent
    static func adding(
        download file: URL, named name: String, as wallpaper: RemoteWallpaper, from origin: WallpaperOrigin, to folder: LibraryFolder
    ) async throws -> ImportedWallpaper {
        var imported = try await adding(to: folder, title: wallpaper.title) { temporary in
            let moved = temporary.appending(path: name, directoryHint: .notDirectory)
            try FileManager.default.moveItem(at: file, to: moved)
            return moved
        }
        if !wallpaper.creator.isEmpty { imported.creator = wallpaper.creator }
        imported.style = wallpaper.style
        imported.origin = origin
        return imported
    }

    /// Puts a scene into the library folder and draws its thumbnail.
    @concurrent
    static func adding(_ scene: WallpaperScene, to folder: LibraryFolder) async throws -> ImportedWallpaper {
        try await adding(to: folder, title: scene.title) { try scene.write(to: $0) }
    }

    /// - Parameter write: Puts the file into the folder it gets.
    private static func adding(
        to folder: LibraryFolder, title: String, write: (URL) throws -> URL
    ) async throws -> ImportedWallpaper {
        // Quitting halfway leaves nothing unfinished in the library. macOS cleans up this folder.
        let id = UUID(), files = FileManager.default, temporary = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder.videos, create: true
        )
        defer { try? files.removeItem(at: temporary) }
        let (wallpaper, picture) = try await read(try write(temporary), id: id, title: title)
        try files.moveItem(at: temporary, to: folder.wallpaperFolder(of: id))
        Thumbnails.save(picture, to: folder.thumbnail(of: id))
        return wallpaper
    }

    /// Describes a file that is already in the library folder, and makes its thumbnail.
    @concurrent
    static func finding(_ file: URL, id: UUID, in folder: LibraryFolder) async throws -> ImportedWallpaper {
        let (wallpaper, picture) = try await read(file, id: id, title: title(for: file))
        Thumbnails.save(picture, to: folder.thumbnail(of: id))
        return wallpaper
    }

    private static func read(_ file: URL, id: UUID, title: String) async throws -> (ImportedWallpaper, CGImage) {
        let name = file.lastPathComponent, size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if WallpaperScene.isScene(fileName: name) {
            let scene = try WallpaperScene(fileName: name), picture = try await Thumbnails.make(from: file)
            return (ImportedWallpaper(
                id: id, title: title, creator: AppInfo.name, style: scene.style, mood: scene.mood, fileName: name,
                fileSize: size, color: scene.color
            ), picture)
        }
        let details = try await VideoFile.details(of: file), picture = try await Thumbnails.make(from: file)
        return (ImportedWallpaper(
            id: id, title: title, creator: details.creator, fileName: name, fileSize: size, width: details.width,
            height: details.height, duration: details.duration, frameRate: details.frameRate,
            color: DominantColor(of: picture)
        ), picture)
    }

    /// The file name without its ending, with spaces where file names often have underscores. Scenes have
    /// names of their own.
    static func title(for file: URL) -> String {
        if let scene = try? WallpaperScene(fileName: file.lastPathComponent) { return scene.title }
        return file.deletingPathExtension().lastPathComponent
            .replacing("_", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
