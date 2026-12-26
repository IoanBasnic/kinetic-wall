import Foundation
import SwiftData
import Testing
@testable import KineticWall

/// A library, an engine with pretend displays, a clock, and what is on the desktop.
@MainActor
final class PretendMac {
    let temporary: TemporaryLibrary
    let defaults = TemporaryDefaults()
    let clock = FakeClock()
    private(set) var desk: PretendDesk
    private(set) var desktop: Desktop

    /// - Parameter titles: Wallpapers without files, in the order of the library.
    init(displays: [Display], wallpapers titles: [String] = []) throws {
        temporary = try TemporaryLibrary()
        desk = PretendDesk(displays: displays, defaults: defaults)
        for (index, title) in titles.enumerated() {
            temporary.library.insert(.sample(title, added: Date(timeIntervalSinceReferenceDate: Double(-index))))
        }
        temporary.library.save()
        desktop = Self.desktop(temporary.library, desk.engine, defaults, clock)
        desktop.restore()
    }

    private static func desktop(
        _ library: Library, _ engine: WallpaperEngine, _ defaults: UserDefaults, _ clock: FakeClock
    ) -> Desktop {
        let player = PlaylistPlayer(clock: clock.clock, random: SeededRandom(state: 1), defaults: defaults)
        return Desktop(library: library, engine: engine, defaults: defaults, player: player)
    }

    /// Quits and starts the app again.
    func restart() throws {
        desk.engine.show(nil)
        try temporary.restart()
        desk = PretendDesk(displays: desk.displays, defaults: defaults)
        desktop = Self.desktop(temporary.library, desk.engine, defaults, clock)
        desktop.restore()
    }

    /// Adds a playlist with these wallpapers.
    @discardableResult
    func addPlaylist(
        _ name: String, _ titles: [String], rule: Playlist.ChangeRule = .interval(minutes: 30), isShuffled: Bool = false
    ) throws -> Playlist {
        let playlist = temporary.library.addPlaylist(named: name, wallpapers: try titles.map(wallpaper))
        playlist.rule = rule
        playlist.isShuffled = isShuffled
        temporary.library.save()
        return playlist
    }

    func playlist(_ name: String) throws -> Playlist {
        let request = FetchDescriptor<Playlist>(predicate: #Predicate { $0.name == name })
        return try #require(temporary.library.container.mainContext.fetch(request).first)
    }

    func connect(_ displays: [Display]) {
        desk.displays = displays
        desk.engine.displaysDidChange()
    }

    func wallpaper(_ title: String) throws -> Wallpaper {
        try temporary.wallpaper(title)
    }

    /// The titles of the wallpapers on the connected displays, from left to right.
    var shown: [String?] {
        desk.displays.map { display in
            temporary.titles.first { title in
                (try? wallpaper(title)).map { desktop.displays(showing: $0).contains(display) } ?? false
            }
        }
    }

    /// The titles of the videos that the engine really shows.
    var playing: Set<String> { Set(desk.activeRenderers.map { $0.video.deletingPathExtension().lastPathComponent }) }
}

extension Desktop {
    func set(_ wallpaper: Wallpaper) { set(wallpaper.choice) }
    func set(_ wallpaper: Wallpaper, on display: Display) { set(wallpaper.choice, on: display) }
}
