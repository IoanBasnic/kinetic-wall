import AVFoundation
import SwiftData
import Testing
@testable import KineticWall

@MainActor
struct LibraryTests {
    private let temporary: TemporaryLibrary
    private var library: Library { temporary.library }

    init() throws { temporary = try TemporaryLibrary() }

    // MARK: Adding

    @Test func addingCopiesTheVideoAndReadsItsDetails() async throws {
        let file = try await temporary.clip("ocean_at_dusk.MOV")
        let wallpaper = try #require(await library.add([file]).first)

        #expect(wallpaper.title == "ocean at dusk")
        #expect(wallpaper.creator == "")
        #expect(wallpaper.width == 320 && wallpaper.height == 180)
        #expect(wallpaper.duration == 0.5)
        #expect(wallpaper.frameRate == 30)
        #expect(wallpaper.color == .blue, "The clip has a blue background")
        #expect(wallpaper.style == nil && wallpaper.mood == nil && !wallpaper.isFavorite)
        #expect(temporary.titles == ["ocean at dusk"] && library.count == 1)

        let folder = wallpaper.id.uuidString
        #expect(try temporary.contents(of: temporary.folder.videos) == [folder, "\(folder)/ocean_at_dusk.MOV"])
        #expect(try Data(contentsOf: library.file(of: wallpaper)) == Data(contentsOf: file), "The original stays where it is")
        #expect(wallpaper.fileSize == (try Data(contentsOf: file)).count)
        #expect(try temporary.contents(of: temporary.folder.thumbnails) == ["\(folder).jpg"])
        #expect(library.progress == nil && library.problems.isEmpty)
    }

    @Test func filesThatCannotBePlayedAreRejectedWithAReason() async throws {
        let good = try await temporary.clip("good.mov")
        let text = good.deletingLastPathComponent().appending(path: "notes.mov")
        try Data("not a video".utf8).write(to: text)
        let missing = good.deletingLastPathComponent().appending(path: "gone.mp4")

        let added = await library.add([text, good, missing])
        #expect(added.map(\.title) == ["good"])
        #expect(library.problems.count == 2)
        #expect(library.problems.contains { $0.contains("“notes.mov” can’t be played") })
        #expect(library.problems.contains { $0.contains("“gone.mp4” can’t be found") })
        #expect(try temporary.contents(of: temporary.folder.videos).count == 2, "Nothing is left of the others")
        #expect(try temporary.contents(of: temporary.folder.thumbnails).count == 1)
        library.dismissProblems()
        #expect(library.problems.isEmpty)
    }

    @Test func aFullDiskOrMissingFolderIsReported() async throws {
        let file = try await temporary.clip("clip.mov")
        try FileManager.default.removeItem(at: temporary.folder.videos)
        #expect(await library.add([file]).isEmpty)
        #expect(library.problems.first?.contains("“clip.mov” can’t be added.") == true)
        #expect(library.count == 0)
    }

    /// Without unlocking, the user could never delete the wallpaper.
    @Test func aLockedFileCanBeAddedAndDeleted() async throws {
        let file = try await temporary.clip("locked.mov"), path = file.path(percentEncoded: false)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path) }
        let wallpaper = try #require(await library.add([file]).first)
        library.delete(wallpaper)
        #expect(library.problems.isEmpty && library.count == 0)
        #expect(try temporary.contents(of: temporary.folder.videos).isEmpty)
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.immutable] as? Bool == true, "The original stays locked")
    }

    /// Otherwise the wallpaper would break as soon as the original is deleted.
    @Test func aLinkAddsTheVideoItPointsTo() async throws {
        let file = try await temporary.clip("original.mov")
        let link = file.deletingLastPathComponent().appending(path: "shortcut.mov")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let wallpaper = try #require(await library.add([link]).first)
        try FileManager.default.removeItem(at: file)
        #expect(wallpaper.title == "shortcut")
        #expect(FileManager.default.fileExists(atPath: library.file(of: wallpaper).path(percentEncoded: false)))
    }

    @Test func twoFilesWithTheSameNameStaySeparate() async throws {
        let file = try await temporary.clip("clip.mov")
        let added = await library.add([file, file])
        #expect(added.count == 2)
        #expect(library.file(of: added[0]) != library.file(of: added[1]))
        library.delete(added[0])
        #expect(FileManager.default.fileExists(atPath: library.file(of: added[1]).path(percentEncoded: false)))
    }

    @Test func theOrderOfTheFilesIsKeptAndNewOnesComeFirst() async throws {
        var files: [URL] = []
        for name in ["one", "two", "three", "four", "five"] { files.append(try await temporary.clip("\(name).mov")) }
        await library.add(Array(files.prefix(4)))
        #expect(temporary.titles == ["one", "two", "three", "four"])
        await library.add([files[4]])
        #expect(temporary.titles == ["five", "one", "two", "three", "four"])
    }

    @Test func uprightVideosAreTallerThanWide() async throws {
        let file = try await temporary.clip("plain.mov")
        let source = AVURLAsset(url: file), turned = AVMutableComposition()
        let track = try #require(try await source.loadTracks(withMediaType: .video).first)
        let copy = try #require(turned.addMutableTrack(withMediaType: .video, preferredTrackID: 1))
        try await copy.insertTimeRange(track.load(.timeRange), of: track, at: .zero)
        copy.preferredTransform = CGAffineTransform(rotationAngle: .pi / 2)
        let upright = file.deletingLastPathComponent().appending(path: "upright.mov")
        try await #require(AVAssetExportSession(asset: turned, presetName: AVAssetExportPresetPassthrough)).export(to: upright, as: .mov)

        let wallpaper = try #require(await library.add([upright]).first)
        #expect(wallpaper.width == 180 && wallpaper.height == 320)
        let picture = try #require(await library.thumbnails.image(of: wallpaper.id, from: library.file(of: wallpaper)))
        #expect(picture.width < picture.height)
    }

    // MARK: Keeping

    @Test func everythingSurvivesARestart() async throws {
        let wallpaper = try #require(await library.add([try await temporary.clip("clip.mov")]).first)
        let id = wallpaper.id
        wallpaper.title = "A better title"
        wallpaper.creator = "Me"
        wallpaper.isFavorite = true
        wallpaper.style = .nature
        wallpaper.mood = .calm
        wallpaper.color = .teal
        library.save()

        try temporary.restart()
        let found = try #require(library.wallpaper(id))
        #expect(found.title == "A better title" && found.creator == "Me" && found.isFavorite)
        #expect(found.style == .nature && found.mood == .calm && found.color == .teal)
        #expect(FileManager.default.fileExists(atPath: library.file(of: found).path(percentEncoded: false)))
    }

    /// `Library-v1.store` was written by the first version with a library. If this fails after a change to
    /// `Wallpaper`, the change needs a new schema version. Never replace the file.
    @Test func librariesOfTheFirstVersionStayReadable() throws {
        final class InThisBundle {}
        let stored = try #require(Bundle(for: InThisBundle.self).url(forResource: "Library-v1", withExtension: "store"))
        let folder = LibraryFolder.trial(in: temporary.folder.root.appending(path: "v1"))
        try folder.create()
        try FileManager.default.copyItem(at: stored, to: folder.database)

        let library = try Library(folder: folder)
        #expect(library.count == 2)
        let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let ocean = try #require(library.wallpaper(id))
        #expect(ocean.title == "Ocean" && ocean.creator == "Ana" && ocean.isFavorite && ocean.fileName == "Ocean.mov")
        #expect(ocean.style == .nature && ocean.mood == .calm && ocean.color == .blue)
        #expect(ocean.width == 3840 && ocean.height == 2160 && ocean.duration == 12.5 && ocean.frameRate == 30)
        #expect(library.wallpaper(after: id)?.title == "Forest")
    }

    @Test func aDamagedDatabaseIsReportedAndLeftAlone() throws {
        let folder = LibraryFolder.trial(in: temporary.folder.root.appending(path: "damaged"))
        try folder.create()
        let damaged = Data("this is not a database".utf8)
        try damaged.write(to: folder.database)
        #expect(throws: (any Error).self) { try Library(folder: folder) }
        #expect(try Data(contentsOf: folder.database) == damaged)
    }

    @Test func deletingRemovesTheEntryAndItsFiles() async throws {
        let added = await library.add([try await temporary.clip("one.mov"), try await temporary.clip("two.mov")])
        let id = added[0].id
        library.delete(added[0])
        #expect(library.wallpaper(id) == nil)
        #expect(temporary.titles == ["two"] && library.count == 1)
        let rest = added[1].id.uuidString
        #expect(try temporary.contents(of: temporary.folder.videos) == [rest, "\(rest)/two.mov"])
        #expect(try temporary.contents(of: temporary.folder.thumbnails) == ["\(rest).jpg"])

        try temporary.restart()
        #expect(temporary.titles == ["two"] && library.count == 1)
    }

    @Test func aWallpaperWhoseFileIsGoneCanStillBeDeleted() async throws {
        let wallpaper = try #require(await library.add([try await temporary.clip("one.mov")]).first)
        try FileManager.default.removeItem(at: library.file(of: wallpaper))
        library.delete(wallpaper)
        #expect(temporary.titles.isEmpty)
        #expect(library.problems.isEmpty)
    }

    @Test func theNextWallpaperStartsOverAtTheEnd() async throws {
        #expect(library.wallpaper(after: UUID()) == nil, "The library is empty")
        let added = await library.add([
            try await temporary.clip("one.mov"), try await temporary.clip("two.mov"), try await temporary.clip("three.mov"),
        ])
        #expect(library.wallpaper(after: added[0].id)?.title == "two")
        #expect(library.wallpaper(after: added[2].id)?.title == "one")
        #expect(library.wallpaper(after: UUID())?.title == "one", "Its wallpaper was deleted")
    }

    /// The user may have put something else into the folder with Finder.
    @Test func deletingLeavesOtherFilesAlone() async throws {
        let wallpaper = try #require(await library.add([try await temporary.clip("one.mov")]).first)
        let note = library.file(of: wallpaper).deletingLastPathComponent().appending(path: "note.txt")
        try Data("keep me".utf8).write(to: note)
        library.delete(wallpaper)
        #expect(library.count == 0 && library.problems.isEmpty)
        #expect(FileManager.default.fileExists(atPath: note.path(percentEncoded: false)))
    }

    // MARK: Recovering

    @Test func videosComeBackAfterADamagedDatabaseWasRemoved() async throws {
        var files: [URL] = []
        for name in ["one", "two_words", "three"] { files.append(try await temporary.clip("\(name).mov")) }
        for file in files { await library.add([file]) }
        let ids = Set(try ["one", "two words", "three"].map { try temporary.wallpaper($0).id })
        #expect(temporary.titles == ["three", "two words", "one"])

        try temporary.restart(withoutDatabase: true)
        #expect(library.count == 0)
        #expect(await library.recoverWallpapers())
        #expect(temporary.titles == ["three", "two words", "one"], "In the same order as before")
        #expect(Set(try ["one", "two words", "three"].map { try temporary.wallpaper($0).id }) == ids, "So the desktop finds them")
        #expect(try temporary.wallpaper("one").width == 320)
        #expect(library.problems.isEmpty && library.progress == nil)

        #expect(await !library.recoverWallpapers())
        #expect(library.count == 3, "Nothing is added twice")
    }

    @Test func onlyLostVideosAreRecovered() async throws {
        let kept = try #require(await library.add([try await temporary.clip("kept.mov")]).first)
        kept.title = "My own title"
        library.save()
        // As if the app had quit between copying the second video and saving its entry.
        let lost = temporary.folder.wallpaperFolder(of: UUID())
        try FileManager.default.createDirectory(at: lost, withIntermediateDirectories: false)
        try FileManager.default.copyItem(at: library.file(of: kept), to: lost.appending(path: "lost.mov"))
        // Neither of these is a video of the library.
        try Data().write(to: temporary.folder.videos.appending(path: "stray file.txt"))
        try FileManager.default.createDirectory(at: temporary.folder.wallpaperFolder(of: UUID()), withIntermediateDirectories: false)

        await library.recoverWallpapers()
        #expect(Set(temporary.titles) == ["My own title", "lost"])
        #expect(library.problems.isEmpty)
    }

    // MARK: Cache

    @Test func missingThumbnailsAreMadeAgain() async throws {
        let wallpaper = try #require(await library.add([try await temporary.clip("clip.mov")]).first)
        let before = await library.storageUse()
        #expect(before.videos > 0 && before.cache > 0)

        library.clearCache()
        #expect(library.problems.isEmpty)
        #expect(await library.storageUse() == Library.StorageUse(videos: before.videos, cache: 0))
        #expect(library.thumbnails.imageInMemory(of: wallpaper.id) == nil)

        let image = await library.thumbnails.image(of: wallpaper.id, from: library.file(of: wallpaper))
        #expect(image?.width == 320)
        #expect(try temporary.contents(of: temporary.folder.thumbnails).count == 1)
        #expect(library.thumbnails.imageInMemory(of: wallpaper.id) != nil)
    }

    @Test func manyThumbnailsAtOnceAllArrive() async throws {
        let file = try await temporary.clip("clip.mov")
        let added = await library.add(Array(repeating: file, count: 12))
        #expect(added.count == 12)
        library.clearCache()
        let thumbnails = library.thumbnails
        let requests = added.map { wallpaper in
            let id = wallpaper.id, video = library.file(of: wallpaper)
            return Task { await thumbnails.image(of: id, from: video) != nil }
        }
        // Some tiles scroll out of view before it is their turn.
        requests[3].cancel()
        requests[7].cancel()
        for (index, request) in requests.enumerated() where ![3, 7].contains(index) {
            #expect(await request.value)
        }
    }
}

struct ImportedWallpaperTests {
    @Test(arguments: [
        ("/a/Ocean.mov", "Ocean"), ("/a/city_lights_at_night.mp4", "city lights at night"),
        ("/a/ spaces .mov", "spaces"), ("/a/v1.2 final.MOV", "v1.2 final"),
    ])
    func titlesComeFromTheFileName(path: String, title: String) {
        #expect(ImportedWallpaper.title(for: URL(filePath: path)) == title)
    }
}
