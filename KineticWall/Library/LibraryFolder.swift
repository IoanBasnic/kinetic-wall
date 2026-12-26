import Foundation

/// Where the library keeps its files.
nonisolated struct LibraryFolder: Sendable {
    /// Holds what can't be replaced: the wallpapers and the database.
    let root: URL
    /// Holds what the app can make again. macOS may empty it when space runs low.
    let cache: URL

    static let standard = LibraryFolder(root: AppInfo.supportFolder, cache: AppInfo.cacheFolder)

    /// Keeps everything in one place, for tests and trials.
    static func trial(in folder: URL) -> LibraryFolder {
        LibraryFolder(
            root: folder.appending(path: "Support", directoryHint: .isDirectory),
            cache: folder.appending(path: "Cache", directoryHint: .isDirectory)
        )
    }

    var database: URL { root.appending(path: "Library.store", directoryHint: .notDirectory) }
    /// Also holds the small files of scenes. The folder has kept the name from before there were any.
    var videos: URL { root.appending(path: "Videos", directoryHint: .isDirectory) }
    var thumbnails: URL { cache.appending(path: "Thumbnails", directoryHint: .isDirectory) }

    /// Each wallpaper has a folder of its own, so that its file can keep its name.
    func wallpaperFolder(of id: UUID) -> URL {
        videos.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    /// The identifiers of all wallpapers that are really there.
    var storedWallpapers: Set<UUID> {
        let names = try? FileManager.default.contentsOfDirectory(atPath: videos.path(percentEncoded: false))
        return Set((names ?? []).compactMap(UUID.init))
    }

    /// The file in one of the folders, and when it was added.
    func storedFile(_ id: UUID) -> (file: URL, added: Date)? {
        let folder = wallpaperFolder(of: id)
        guard let file = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        ).first else { return nil }
        return (file, (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now)
    }

    func thumbnail(of id: UUID) -> URL {
        thumbnails.appending(path: "\(id.uuidString).jpg", directoryHint: .notDirectory)
    }

    func create() throws {
        for folder in [videos, thumbnails] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// The space that all files in `folder` take up, in bytes.
    @concurrent
    static func size(of folder: URL) async -> Int {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var size = 0
        while let file = files.nextObject() as? URL {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            size += values.totalFileAllocatedSize ?? 0
        }
        return size
    }
}
