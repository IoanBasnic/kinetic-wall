import AppKit
import SwiftUI
import Testing
@testable import KineticWall

extension OnScreen {
    /// Reads and triggers the menu's items without opening it.
    @MainActor
    struct MenuBarTests {
        private let display = Display.pretend("A", slot: 0)

        /// The menu as it would open now.
        private func menu(for mac: PretendMac) -> NSMenu {
            let menu = NSHostingMenu(rootView: Group {
                PlaybackMenu().desktop(mac.desktop)
                Divider()
                AppMenu()
            })
            menu.update()
            return menu
        }

        /// The titles of all items, with a dash for each separator.
        private func titles(of menu: NSMenu) -> [String] {
            menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
        }

        private func isEnabled(_ title: String, in menu: NSMenu) throws -> Bool {
            try #require(menu.item(withTitle: title)).isEnabled
        }

        private func choose(_ title: String, in menu: NSMenu) throws {
            let index = menu.indexOfItem(withTitle: title)
            try #require(index >= 0, "There is no item “\(title)”")
            menu.performActionForItem(at: index)
        }

        @Test func playbackItemsAreOffWithoutAWallpaper() throws {
            let menu = menu(for: try PretendMac(displays: [display], wallpapers: ["one", "two"]))
            #expect(titles(of: menu) == ["Pause", "Next Wallpaper", "-", "Open KineticWall", "-", "Quit KineticWall"])
            #expect(try !isEnabled("Pause", in: menu))
            #expect(try !isEnabled("Next Wallpaper", in: menu))
            #expect(try isEnabled("Open KineticWall", in: menu))
            #expect(try isEnabled("Quit KineticWall", in: menu))
        }

        @Test func pauseAndNextControlTheWallpaper() async throws {
            let mac = try PretendMac(displays: [display], wallpapers: ["one", "two"]), engine = mac.desk.engine
            defer { engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("one"))
            try await eventually("The wallpaper is shown") { mac.desk.windowsMatchDisplays }

            try choose("Pause", in: menu(for: mac))
            #expect(engine.isPaused)
            #expect(mac.desk.playbacks == [.paused])

            try choose("Resume", in: menu(for: mac))
            #expect(!engine.isPaused)
            #expect(mac.desk.playbacks == [.full])

            try choose("Next Wallpaper", in: menu(for: mac))
            #expect(mac.shown == ["two"])
        }

        @Test func theMenuSaysWhyPlaybackIsHeldBack() async throws {
            let mac = try PretendMac(displays: [display], wallpapers: ["one"]), engine = mac.desk.engine
            defer { engine.show(nil) }
            engine.systemDidChange(to: SystemState(isOnBattery: true))
            #expect(titles(of: menu(for: mac)).first == "Pause", "Not without a wallpaper")

            mac.desktop.set(try mac.wallpaper("one"))
            #expect(titles(of: menu(for: mac)).first == "Reduced quality to save battery")
            engine.batteryBehavior = .pause
            #expect(titles(of: menu(for: mac)).first == "Paused to save battery")
            engine.systemDidChange(to: SystemState())
            #expect(titles(of: menu(for: mac)).first == "Pause")
        }

        @Test func aProblemIsShownAtTheTop() async throws {
            let mac = try PretendMac(displays: [display], wallpapers: ["one"]), engine = mac.desk.engine
            defer { engine.show(nil) }
            mac.desk.rendererLoadsAtOnce = false
            mac.desktop.set(try mac.wallpaper("one"))
            mac.desk.renderers[0].failLoading(VideoFile.Problem.missing(file: "one.mov"))
            try await eventually("The problem is reported") { engine.problem != nil }
            #expect(titles(of: menu(for: mac)).first == engine.problem)
        }
    }
}
