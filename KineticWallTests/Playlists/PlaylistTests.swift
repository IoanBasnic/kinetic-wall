import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import KineticWall

/// Playlists in the database.
@MainActor
struct PlaylistTests {
    private let temporary: TemporaryLibrary
    private var library: Library { temporary.library }

    init() throws {
        temporary = try TemporaryLibrary()
        for (index, title) in ["one", "two", "three", "four"].enumerated() {
            temporary.library.insert(.sample(title, added: Date(timeIntervalSinceReferenceDate: Double(-index))))
        }
        temporary.library.save()
    }

    private func wallpapers(_ titles: String...) throws -> [Wallpaper] { try titles.map(temporary.wallpaper) }

    private func titles(of playlist: Playlist) -> [String] { library.contents(of: playlist).map(\.wallpaper.title) }

    private func playlists() throws -> [Playlist] {
        try library.container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\Playlist.position)]))
    }

    // MARK: Contents

    @Test func theOrderAndEverythingElseSurviveARestart() throws {
        let playlist = library.addPlaylist(named: "Evening", wallpapers: try wallpapers("three", "one", "three", "two"))
        playlist.isShuffled = true
        playlist.rule = .interval(minutes: 240)
        library.save()
        let id = playlist.id, entries = playlist.entries

        try temporary.restart()
        let found = try #require(library.playlist(id))
        #expect(found.name == "Evening" && found.isShuffled && found.rule == .interval(minutes: 240) && found.mood == nil)
        #expect(found.entries == entries)
        #expect(titles(of: found) == ["three", "one", "three", "two"], "The same wallpaper can be in it twice")
    }

    @Test func entriesCanBeMovedAndRemoved() throws {
        let playlist = library.addPlaylist(named: "Mix", wallpapers: try wallpapers("one", "two", "three", "two"))
        playlist.entries.move(fromOffsets: [0], toOffset: 3)
        #expect(titles(of: playlist) == ["two", "three", "one", "two"])
        playlist.remove(playlist.entries[0])
        #expect(titles(of: playlist) == ["three", "one", "two"], "Only one of the two")
    }

    @Test func aDeletedWallpaperDisappearsFromPlaylists() throws {
        let playlist = library.addPlaylist(named: "Mix", wallpapers: try wallpapers("one", "two", "one", "three"))
        library.delete(try temporary.wallpaper("one"))
        #expect(titles(of: playlist) == ["two", "three"])
        #expect(library.plan(of: playlist).entries.count == 2)
    }

    @Test func newPlaylistsComeLast() throws {
        for name in ["A", "B", "C"] { library.addPlaylist(named: name) }
        library.delete(try playlists()[1])
        library.addPlaylist(named: "D")
        #expect(try playlists().map(\.name) == ["A", "C", "D"])
        #expect(temporary.titles.count == 4, "The wallpapers stay")
    }

    // MARK: Moods

    @Test func aMoodPlaylistContainsWhatHasTheMood() throws {
        let playlist = library.addPlaylist(named: "Calm", mood: .calm)
        #expect(titles(of: playlist).isEmpty)
        for wallpaper in try wallpapers("four", "two") { wallpaper.mood = .calm }
        try temporary.wallpaper("one").mood = .dark
        #expect(titles(of: playlist) == ["two", "four"], "In the order of the library")
        #expect(library.plan(of: playlist).entries.map(\.id) == library.plan(of: playlist).entries.map(\.id), "Always the same entries")

        playlist.mood = .dark
        #expect(titles(of: playlist) == ["one"])
        playlist.mood = nil
        #expect(titles(of: playlist).isEmpty)
    }

    @Test func aMoodPlaylistHasNoTimesOfDay() throws {
        let playlist = library.addPlaylist(named: "Day", wallpapers: try wallpapers("one", "two"))
        playlist.rule = .interval(minutes: 60)
        playlist.rule = .timeOfDay
        playlist.mood = .calm
        #expect(playlist.rule == .interval(minutes: 60))
    }

    // MARK: Times of day

    /// The starts as text, in the order of the entries.
    private func starts(of playlist: Playlist) -> [String] {
        playlist.entries.map { entry in entry.start.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "-" }
    }

    @Test func theFirstTimesAreSpreadOverTheDay() throws {
        let playlist = library.addPlaylist(named: "Day", wallpapers: try wallpapers("one", "two", "three", "four"))
        #expect(starts(of: playlist) == ["-", "-", "-", "-"])
        playlist.rule = .timeOfDay
        #expect(starts(of: playlist) == ["01:00", "07:00", "13:00", "19:00"])
        #expect(titles(of: playlist) == ["four", "one", "two", "three"], "Sorted by time")
        #expect(library.plan(of: playlist).entries.map(\.start) == [60, 420, 780, 1140])

        let two = library.addPlaylist(named: "Day and night", wallpapers: try wallpapers("one", "two"))
        two.rule = .timeOfDay
        #expect(starts(of: two) == ["07:00", "19:00"])
        let seven = library.addPlaylist(named: "Week", wallpapers: try wallpapers("one", "one", "one", "one", "one", "one", "one"))
        seven.rule = .timeOfDay
        #expect(seven.entries.allSatisfy { ($0.start ?? 1).isMultiple(of: 5) })
        #expect(Set(seven.entries.map(\.start)).count == 7)
    }

    @Test func timesSetByTheUserAreKept() throws {
        let playlist = library.addPlaylist(named: "Day", wallpapers: try wallpapers("one", "two"))
        playlist.rule = .timeOfDay
        playlist.setStart(6 * 60 + 47, of: playlist.entries[0])
        playlist.rule = .interval(minutes: 5)
        playlist.rule = .timeOfDay
        #expect(starts(of: playlist) == ["06:47", "19:00"])
        playlist.add(try wallpapers("three"))
        #expect(starts(of: playlist) == ["06:47", "19:00", "20:00"], "New ones follow an hour after the last")
        playlist.setStart(5 * 60, of: playlist.entries[2])
        playlist.sortByStart()
        #expect(titles(of: playlist) == ["three", "one", "two"])
    }

    @Test func addingLateInTheEveningGoesPastMidnight() throws {
        let playlist = library.addPlaylist(named: "Day")
        playlist.rule = .timeOfDay
        playlist.add(try wallpapers("one"))
        #expect(starts(of: playlist) == ["07:00"])
        playlist.setStart(23 * 60 + 30, of: playlist.entries[0])
        playlist.add(try wallpapers("two"))
        #expect(starts(of: playlist) == ["00:30", "23:30"])
    }

    // MARK: Names

    @Test func intervalsHaveReadableNames() {
        let titles = Playlist.ChangeRule.intervals.map { Playlist.ChangeRule.interval(minutes: $0).title }
        #expect(titles == [
            "Every minute", "Every 5 minutes", "Every 10 minutes", "Every 15 minutes", "Every 30 minutes", "Every hour",
            "Every 2 hours", "Every 4 hours", "Every 8 hours", "Every 12 hours", "Every day",
        ])
        #expect(Playlist.ChangeRule.interval(minutes: 90).title == "Every 1 hour, 30 minutes")
    }

    // MARK: Older libraries

    /// Opens a library that an earlier version of the app has written.
    private func stored(_ name: String) throws -> Library {
        final class InThisBundle {}
        let file = try #require(Bundle(for: InThisBundle.self).url(forResource: name, withExtension: "store"))
        let folder = LibraryFolder.trial(in: temporary.folder.root.appending(path: name))
        if !FileManager.default.fileExists(atPath: folder.database.path(percentEncoded: false)) {
            try folder.create()
            try FileManager.default.copyItem(at: file, to: folder.database)
        }
        return try Library(folder: folder)
    }

    /// `Library-v2.store` was written by the first version with playlists. If this fails after a change to
    /// `Playlist` or `Wallpaper`, the change needs a new schema version. Never replace the file.
    @Test func playlistsOfTheSecondVersionStayReadable() throws {
        let library = try stored("Library-v2")
        #expect(library.count == 3)
        let playlists = try library.container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\Playlist.position)]))
        #expect(playlists.map(\.name) == ["Mix", "Day", "Calm"])
        #expect(playlists.map { library.contents(of: $0).map(\.wallpaper.title) }
            == [["City", "Ocean", "City"], ["Ocean", "Forest"], ["Ocean", "Forest"]])
        #expect(playlists.map(\.rule) == [.interval(minutes: 120), .timeOfDay, .interval(minutes: 30)])
        #expect(playlists.map(\.isShuffled) == [true, false, false])
        #expect(playlists.map(\.mood) == [nil, nil, .calm])
        #expect(playlists[1].entries.map(\.start) == [6 * 60 + 47, 19 * 60])
        #expect(try library.container.mainContext.fetch(FetchDescriptor<Wallpaper>()).allSatisfy { $0.origin == nil })
    }

    /// `Library-v3.store` was written by the first version with connectors. If this fails after a change to
    /// `Playlist` or `Wallpaper`, the change needs a new schema version. Never replace the file.
    @Test func downloadsOfTheThirdVersionStayReadable() throws {
        let library = try stored("Library-v3")
        #expect(library.count == 3)
        let film = try #require(URL(string: "https://walls.s3.eu-central-1.amazonaws.com/a%20b.mp4")), moon = try #require(URL(string: "https://example.com/moon"))
        #expect(library.wallpaper(from: film)?.origin == WallpaperOrigin(source: film, name: "My bucket", page: nil))
        #expect(library.wallpaper(from: moon)?.origin == WallpaperOrigin(source: moon, name: "NASA", page: URL(string: "https://example.com/about/moon")))
        let mix = try #require(library.container.mainContext.fetch(FetchDescriptor<Playlist>()).first)
        #expect(library.contents(of: mix).map(\.wallpaper.title) == ["Moon", "Ocean", "Film"])
        #expect(library.contents(of: mix).map(\.wallpaper.origin?.name) == ["NASA", nil, "My bucket"])
        #expect(try library.container.mainContext.fetch(FetchDescriptor(predicate: Wallpaper.downloaded)).count == 2)
    }

    @Test func aLibraryWithoutPlaylistsCanBeUpgraded() throws {
        var library = try stored("Library-v1")
        #expect(library.count == 2)
        let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let ocean = try #require(library.wallpaper(id))
        #expect(ocean.isFavorite && ocean.style == .nature && ocean.mood == .calm)

        library.addPlaylist(named: "New", wallpapers: [ocean])
        library.addPlaylist(named: "Calm", mood: .calm)
        library = try stored("Library-v1")
        #expect(library.count == 2 && library.problems.isEmpty)
        let playlists = try library.container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\Playlist.position)]))
        #expect(playlists.map(\.name) == ["New", "Calm"])
        #expect(playlists.map { library.contents(of: $0).map(\.wallpaper.title) } == [["Ocean"], ["Ocean"]])
    }
}
