import AppKit
import Foundation
import SwiftUI
import Testing
@testable import KineticWall

/// Scenes are wallpapers like all others, only without a video.
@MainActor
struct LibrarySceneTests {
    private let temporary: TemporaryLibrary
    private var library: Library { temporary.library }

    init() throws { temporary = try TemporaryLibrary() }

    @Test(arguments: WallpaperScene.allCases)
    func aSceneBecomesAWallpaper(scene: WallpaperScene) async throws {
        let wallpaper = try #require(await library.add(scene))
        #expect(wallpaper.isScene && wallpaper.title == scene.title && wallpaper.creator == "KineticWall")
        #expect(wallpaper.style == scene.style && wallpaper.mood == scene.mood && wallpaper.color == scene.color.family)
        #expect(wallpaper.summary == "Interactive scene" && wallpaper.resolution == nil)
        #expect(library.count == 1 && library.problems.isEmpty)
        #expect(library.file(of: wallpaper).lastPathComponent == "\(scene.rawValue).scene")
        #expect(FileManager.default.fileExists(atPath: library.file(of: wallpaper).path(percentEncoded: false)))

        library.clearCache()
        let thumbnail = try #require(await library.thumbnails.image(of: wallpaper.id, from: library.file(of: wallpaper)))
        #expect(thumbnail.width == 640 && thumbnail.height == 360, "It can be drawn again")
    }

    @Test func aSceneIsAddedOnlyOnce() async throws {
        let first = try #require(await library.add(.rain))
        first.title = "My rain"
        library.save()
        #expect(await library.add(.rain) === first)
        _ = await library.add(.drift)
        #expect(temporary.titles == ["Color Drift", "My rain"])
        #expect(first.title == "My rain", "Its title stays")
    }

    /// Nobody would look for its tiny file in the Trash.
    @Test func aDeletedSceneIsNotMovedToTheTrash() async throws {
        var trash: [String] = []
        let library = try Library(folder: temporary.folder, discard: { file in
            trash.append(file.lastPathComponent)
            try FileManager.default.removeItem(at: file)
        })
        let scene = try #require(await library.add(.fireflies)), video = try #require(await library.add([temporary.clip("one.mov")]).first)
        library.delete(scene)
        #expect(library.count == 1 && trash.isEmpty)
        library.delete(video)
        #expect(library.count == 0 && trash == ["one.mov"])
        #expect(try temporary.contents(of: temporary.folder.videos).isEmpty)
        #expect(await library.add(.fireflies) != nil, "It can be added again")
    }

    @Test func scenesSurviveARestartAndALostDatabase() async throws {
        let rain = try #require(await library.add(.rain)), id = rain.id
        rain.mood = .dark
        library.save()
        try temporary.restart()
        #expect(try temporary.wallpaper("Night Rain").isScene && temporary.wallpaper("Night Rain").mood == .dark)

        try temporary.restart(withoutDatabase: true)
        #expect(await library.recoverWallpapers())
        let recovered = try temporary.wallpaper("Night Rain")
        #expect(recovered.id == id && recovered.isScene && recovered.mood == .cozy)
    }

    @Test func aSceneFitsEveryResolution() async throws {
        _ = await library.add(.rain)
        _ = await library.add([try await temporary.clip("small.mov")])
        let all = try ["small", "Night Rain"].map(temporary.wallpaper)
        #expect(LibraryFilter(resolution: .atLeast4K).apply(to: all).map(\.title) == ["Night Rain"])
        #expect(LibraryFilter(resolution: .upTo1080p).apply(to: all).map(\.title) == ["small", "Night Rain"])
        #expect(LibraryFilter(style: .city).apply(to: all).map(\.title) == ["Night Rain"])
    }

    @Test func aMoodPlaylistFindsScenes() async throws {
        _ = await library.add(.rain)
        let playlist = library.addPlaylist(named: "Cozy", mood: .cozy)
        #expect(library.contents(of: playlist).map(\.wallpaper.title) == ["Night Rain"])
    }
}

extension OnScreen {
    @MainActor
    struct SceneMenuTests {
        /// What only makes sense for a video is missing.
        @Test func aSceneCannotBeEditedOrShownInFinder() async throws {
            let mac = try PretendMac(displays: [.pretend("A", slot: 0)]), library = mac.temporary.library
            defer { mac.desk.engine.show(nil) }
            let scene = try #require(await library.add(.drift))
            let menu = NSHostingMenu(rootView: WallpaperMenu(wallpaper: scene).desktop(mac.desktop).environment(Navigation(defaults: TemporaryDefaults())))
            menu.update()
            #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Set Wallpaper", "Add to Favorites", "Add to Playlist", "Delete…"])

            menu.performActionForItem(at: menu.indexOfItem(withTitle: "Set Wallpaper"))
            #expect(mac.desktop.displays(showing: scene).count == 1)
            #expect(mac.desk.activeRenderers.map(\.video.lastPathComponent) == ["drift.scene"], "The engine gets its file")
        }
    }
}
