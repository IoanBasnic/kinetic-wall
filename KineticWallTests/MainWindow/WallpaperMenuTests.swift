import AppKit
import SwiftUI
import Testing
@testable import KineticWall

extension OnScreen {
    /// The context menu of a wallpaper, which also picks the display.
    @MainActor
    struct WallpaperMenuTests {
        private let a = Display.pretend("A", slot: 0)
        private let b = Display.pretend("B", slot: 1)

        private func menu(for title: String, on mac: PretendMac, navigation: Navigation? = nil, lockScreen: LockScreen? = nil) throws -> NSMenu {
            let menu = NSHostingMenu(rootView: WallpaperMenu(wallpaper: try mac.wallpaper(title))
                .desktop(mac.desktop)
                .environment(lockScreen ?? .pretend())
                .environment(navigation ?? Navigation(defaults: TemporaryDefaults())))
            menu.update()
            return menu
        }

        private func choose(_ title: String, in menu: NSMenu) throws {
            let index = menu.indexOfItem(withTitle: title)
            try #require(index >= 0, "There is no item “\(title)” in \(menu.items.map(\.title))")
            menu.performActionForItem(at: index)
        }

        @Test func aSingleDisplayNeedsNoChoice() throws {
            let mac = try PretendMac(displays: [a], wallpapers: ["one", "two"])
            defer { mac.desk.engine.show(nil) }
            let menu = try menu(for: "two", on: mac)
            #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title)
                == ["Set Desktop", "Set Lock Screen", "Set Both", "Add to Favorites", "Add to Playlist", "Edit a Copy…", "Show in Finder", "Delete…"])
            try choose("Set Desktop", in: menu)
            #expect(mac.shown == ["two"])
        }

        @Test func desktopAndLockScreenCanBeDifferent() throws {
            let mac = try PretendMac(displays: [a, b], wallpapers: ["one", "two", "three"]), lockScreen = LockScreen.pretend()
            defer { mac.desk.engine.show(nil) }
            var locked: Set<String> = []
            mac.desktop.didUpdate = { files in locked = Set([a, b].compactMap { files[$0.id]?.deletingPathExtension().lastPathComponent }) }
            try choose("Set Both", in: menu(for: "one", on: mac, lockScreen: lockScreen))
            #expect(mac.shown == ["one", "one"] && locked == ["one"] && lockScreen.isOn)
            try choose("Set Lock Screen", in: menu(for: "two", on: mac, lockScreen: lockScreen))
            #expect(mac.shown == ["one", "one"] && locked == ["two"])

            // Only one desktop changes, and the Lock Screen keeps what it had.
            try choose("Set Both", in: menu(for: "one", on: mac, lockScreen: lockScreen))
            let displays = try #require(try menu(for: "three", on: mac, lockScreen: lockScreen).item(withTitle: "Set Desktop")?.submenu)
            displays.update()
            try choose("Display B", in: displays)
            #expect(mac.shown == ["one", "three"] && locked == ["one"])
        }

        @Test func eachDisplayCanBeChosen() throws {
            let mac = try PretendMac(displays: [a, b], wallpapers: ["one", "two"])
            defer { mac.desk.engine.show(nil) }

            /// The part of the menu that lists the displays, as it would open now.
            func displays(for title: String) throws -> NSMenu {
                let menu = try #require(try menu(for: title, on: mac).item(withTitle: "Set Desktop")?.submenu)
                menu.update()
                return menu
            }
            func checked(for title: String) throws -> [String] {
                try displays(for: title).items.filter { $0.state == .on }.map(\.title)
            }

            #expect(try displays(for: "one").items.filter { !$0.isSeparatorItem }.map(\.title)
                == ["On All Displays", "Display A", "Display B"])
            try choose("On All Displays", in: displays(for: "one"))
            #expect(mac.shown == ["one", "one"])
            #expect(try checked(for: "one") == ["Display A", "Display B"])

            try choose("Display B", in: displays(for: "two"))
            #expect(mac.shown == ["one", "two"])
            #expect(try checked(for: "one") == ["Display A"])
            #expect(try checked(for: "two") == ["Display B"])
        }

        @Test func favoritesAreKept() throws {
            let mac = try PretendMac(displays: [a], wallpapers: ["one"])
            try choose("Add to Favorites", in: menu(for: "one", on: mac))
            try mac.restart()
            #expect(try mac.wallpaper("one").isFavorite)
            try choose("Remove from Favorites", in: menu(for: "one", on: mac))
            #expect(try !mac.wallpaper("one").isFavorite)
        }

        @Test func aWallpaperCanBeAddedToAPlaylist() throws {
            let mac = try PretendMac(displays: [a], wallpapers: ["one", "two"]), library = mac.temporary.library
            let evening = try mac.addPlaylist("Evening", ["two"])
            library.addPlaylist(named: "Calm", mood: .calm)
            let navigation = Navigation(defaults: TemporaryDefaults())

            func playlists() throws -> NSMenu {
                let menu = try #require(try menu(for: "one", on: mac, navigation: navigation).item(withTitle: "Add to Playlist")?.submenu)
                menu.update()
                return menu
            }
            #expect(try playlists().items.filter { !$0.isSeparatorItem }.map(\.title) == ["Evening", "New Playlist"], "Mood playlists fill themselves")
            try choose("Evening", in: playlists())
            #expect(library.contents(of: evening).map(\.wallpaper.title) == ["two", "one"])

            try choose("New Playlist", in: playlists())
            let new = try mac.playlist("New Playlist")
            #expect(library.contents(of: new).map(\.wallpaper.title) == ["one"])
            #expect(navigation.page == .playlists && navigation.path == [.playlist(new)], "It opens to be named")
        }

        @Test func aCopyOpensInTheCreator() async throws {
            let mac = try PretendMac(displays: [a]), navigation = Navigation(defaults: TemporaryDefaults())
            _ = await mac.temporary.library.add([try await mac.temporary.clip("one.mov")])
            try choose("Edit a Copy…", in: menu(for: "one", on: mac, navigation: navigation))
            try await eventually("It opens") { navigation.editor != nil }
            #expect(navigation.page == .creator && navigation.editor?.title == "one")
        }

        @Test func deletingAsksFirst() throws {
            let mac = try PretendMac(displays: [a], wallpapers: ["one"])
            let navigation = Navigation(defaults: TemporaryDefaults())
            try choose("Delete…", in: menu(for: "one", on: mac, navigation: navigation))
            #expect(navigation.itemToDelete == .wallpaper(try mac.wallpaper("one")))
            #expect(mac.temporary.titles == ["one"], "Nothing is deleted yet")
        }
    }
}
