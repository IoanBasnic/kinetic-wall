import Foundation
import SwiftData
import Testing
@testable import KineticWall

/// A library in its own temporary folder. Deleted videos really disappear instead of going to the Trash.
@MainActor
final class TemporaryLibrary {
    let folder: LibraryFolder
    private(set) var library: Library

    init() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        folder = .trial(in: root)
        library = try Self.open(folder)
    }

    deinit { try? FileManager.default.removeItem(at: folder.root.deletingLastPathComponent()) }

    private static func open(_ folder: LibraryFolder) throws -> Library {
        try Library(folder: folder, discard: { try FileManager.default.removeItem(at: $0) })
    }

    /// Opens the same files again, as after quitting and starting the app.
    func restart(withoutDatabase: Bool = false) throws {
        if withoutDatabase {
            // Closes the old one first.
            library = try Self.open(.trial(in: folder.root.appending(path: "empty")))
            try FileManager.default.removeItem(at: folder.database)
        }
        library = try Self.open(folder)
    }

    /// The titles of all wallpapers in the order of the main window.
    var titles: [String] {
        ((try? library.container.mainContext.fetch(FetchDescriptor(sortBy: Library.order))) ?? []).map(\.title)
    }

    func wallpaper(_ title: String) throws -> Wallpaper {
        let request = FetchDescriptor<Wallpaper>(predicate: #Predicate { $0.title == title })
        return try #require(library.container.mainContext.fetch(request).first)
    }

    /// The files and folders in one of the folders.
    func contents(of folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
    }

    /// Writes a tiny clip outside of the library, to be added.
    func clip(_ name: String, _ change: (inout TestVideo) -> Void = { _ in }) async throws -> URL {
        var clip = TestVideo(size: CGSize(width: 320, height: 180), frameCount: 15)
        change(&clip)
        let url = folder.root.deletingLastPathComponent().appending(path: name)
        try await clip.write(to: url)
        return url
    }
}

extension Wallpaper {
    /// A wallpaper without a file.
    static func sample(
        _ title: String, creator: String = "", style: WallpaperStyle? = nil, color: ColorFamily = .blue,
        mood: Mood? = nil, width: Int = 1920, height: Int = 1080, duration: Double = 10, added: Date = .now
    ) -> Wallpaper {
        let wallpaper = Wallpaper(ImportedWallpaper(
            id: UUID(), title: title, creator: creator, fileName: "\(title).mov", fileSize: 1000, width: width, height: height,
            duration: duration, frameRate: 30, color: DominantColor(family: color, red: 0, green: 0, blue: 1)
        ), added: added)
        wallpaper.style = style
        wallpaper.mood = mood
        return wallpaper
    }
}
