import Foundation
import Testing
@testable import KineticWall

extension OnScreen {
    /// Which wallpaper is on which display, across changes of displays and restarts.
    @MainActor
    struct DesktopTests {
        private let a = Display.pretend("A", slot: 0)
        private let b = Display.pretend("B", slot: 1)
        private let c = Display.pretend("C", slot: 2)

        private func mac(_ displays: [Display], wallpapers: [String] = ["one", "two", "three"]) throws -> PretendMac {
            try PretendMac(displays: displays, wallpapers: wallpapers)
        }

        @Test func nothingIsShownAtFirst() throws {
            let mac = try mac([a, b])
            #expect(mac.shown == [nil, nil])
            #expect(mac.desk.engine.displays == [a, b], "They can be chosen right away")
            #expect(!mac.desktop.canShowNext)
            #expect(OnScreen.wallpaperWindows.isEmpty)
        }

        @Test func oneWallpaperCanBeOnAllDisplays() throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("two"))
            #expect(mac.shown == ["two", "two"])
            #expect(mac.playing == ["two"])
        }

        /// The Lock Screen shows the same as the desktop, so it has to hear about every change.
        @Test func everyChangeIsPassedOn() throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            var passedOn: [(files: PerDisplay<URL>, isPaused: Bool, onBattery: BatteryBehavior)] = []
            mac.desktop.didUpdate = { [engine = mac.desk.engine] in passedOn.append(($0, engine.isPaused, engine.batteryBehavior)) }
            func file(_ title: String) throws -> URL { mac.temporary.library.file(of: try mac.wallpaper(title)) }

            mac.desktop.set(try mac.wallpaper("one"))
            #expect(passedOn.last?.files == PerDisplay(shared: try file("one")))
            mac.desktop.set(try mac.wallpaper("two"), on: b)
            let (one, two) = (try file("one"), try file("two"))
            #expect(passedOn.last?.files[a.id] == one && passedOn.last?.files[b.id] == two)
            mac.desk.engine.togglePause()
            #expect(passedOn.last?.isPaused == true)
            mac.desk.engine.batteryBehavior = .pause
            #expect(passedOn.last?.onBattery == .pause)
        }

        /// Notes what the Lock Screen is told, as titles.
        private func followLockScreen(of mac: PretendMac, _ note: @escaping ([String?]) -> Void) {
            mac.desktop.didUpdate = { files in note(mac.desk.displays.map { files[$0.id]?.deletingPathExtension().lastPathComponent }) }
        }

        @Test func theLockScreenCanHaveItsOwn() throws {
            let mac = try mac([a, b]), lockScreen = LockScreen.pretend()
            defer { mac.desk.engine.show(nil) }
            var locked: [String?] = []
            followLockScreen(of: mac) { locked = $0 }
            mac.desktop.use(try mac.wallpaper("one"), for: .both, lockScreen)
            #expect(mac.shown == ["one", "one"] && locked == ["one", "one"])
            #expect(lockScreen.isOn && lockScreen.isGuiding, "The first time, the user has to allow it")

            mac.desktop.use(try mac.wallpaper("two"), for: .lockScreen, lockScreen)
            #expect(mac.shown == ["one", "one"] && locked == ["two", "two"])
            mac.desktop.use(try mac.wallpaper("three"), for: .desktop, lockScreen)
            #expect(mac.shown == ["three", "three"] && locked == ["two", "two"])

            mac.desktop.use(try mac.wallpaper("one"), for: .both, lockScreen)
            #expect(mac.shown == ["one", "one"] && locked == ["one", "one"])
            mac.desktop.showNext()
            #expect(mac.shown == ["two", "two"] && locked == ["two", "two"], "Together until one of them is chosen alone")
        }

        @Test func changingOnlyTheDesktopLeavesTheLockScreenAlone() throws {
            let mac = try mac([a]), lockScreen = LockScreen.pretend()
            defer { mac.desk.engine.show(nil) }
            var locked: [String?] = []
            followLockScreen(of: mac) { locked = $0 }
            // Nobody has asked for the Lock Screen so far, so there is nothing to keep.
            mac.desktop.use(try mac.wallpaper("one"), for: .desktop, lockScreen)
            #expect(mac.desktop.lockScreenWallpaper == nil && !lockScreen.isOn)

            lockScreen.turn(on: true)
            mac.desktop.use(try mac.wallpaper("two"), for: .desktop, lockScreen)
            #expect(mac.shown == ["two"] && locked == ["one"])
            #expect(mac.desktop.lockScreenWallpaper(on: a)?.title == "one" && mac.desktop.wallpaper(on: a)?.title == "two")
            mac.desktop.setLockScreen(nil)
            #expect(locked == ["two"] && mac.desktop.lockScreenWallpaper(on: a)?.title == "two")
        }

        @Test func theLockScreenKeepsItsOwnAcrossRestartsUntilItIsDeleted() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("one"))
            mac.desktop.setLockScreen(try mac.wallpaper("two"))
            try mac.restart()
            var locked: [String?] = []
            followLockScreen(of: mac) { locked = $0 }
            #expect(mac.desktop.lockScreenWallpaper(on: a)?.title == "two" && mac.shown == ["one"])

            mac.temporary.library.delete(try mac.wallpaper("two"))
            #expect(mac.desktop.lockScreenWallpaper == nil && locked == ["one"], "It shows the same as the desktop again")
            try mac.restart()
            #expect(mac.desktop.lockScreenWallpaper == nil)
        }

        @Test func theLockScreenFollowsAPlaylist() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Evening", ["two", "three"])
            var locked: [String?] = []
            followLockScreen(of: mac) { locked = $0 }
            mac.desktop.set(playlist.choice)
            #expect(mac.desktop.playlist(on: a) == playlist && locked == ["two"])
            mac.desktop.showNext()
            #expect(locked == ["three"])
            mac.desktop.setLockScreen(try mac.wallpaper("one"))
            mac.desktop.showNext()
            #expect(mac.shown == ["two"] && locked == ["one"])
        }

        @Test func everyDisplayCanHaveItsOwn() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("one"))
            mac.desktop.set(try mac.wallpaper("two"), on: b)
            #expect(mac.shown == ["one", "two"])
            try await eventually("The engine follows") { mac.playing == ["one", "two"] }

            mac.desktop.set(try mac.wallpaper("three"))
            #expect(mac.shown == ["three", "three"], "All displays are the same again")
        }

        @Test func everythingIsRestoredAfterARestart() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("three"))
            try mac.restart()
            #expect(mac.shown == ["three", "three"])

            mac.desktop.set(try mac.wallpaper("two"), on: a)
            mac.desk.engine.togglePause()
            try mac.restart()
            #expect(mac.shown == ["two", "three"])
            #expect(mac.playing == ["two", "three"])
            #expect(mac.desk.engine.isPaused)
            #expect(mac.desk.playbacks.allSatisfy { $0 == .paused })
        }

        @Test func aDisplayGetsItsWallpaperBackWhenItReturns() throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("one"))
            mac.desktop.set(try mac.wallpaper("two"), on: b)

            mac.connect([a])
            mac.desktop.set(try mac.wallpaper("three"))
            try mac.restart()
            #expect(mac.shown == ["three"])
            mac.connect([a, b])
            #expect(mac.shown == ["three", "two"])
            mac.connect([a, b, c])
            #expect(mac.shown == ["three", "two", "three"], "A new display shows the shared one")
        }

        @Test func nextGoesThroughTheLibraryAndStartsOver() throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("two"))
            #expect(mac.desktop.canShowNext)
            mac.desktop.showNext()
            #expect(mac.shown == ["three", "three"])
            mac.desktop.showNext()
            #expect(mac.shown == ["one", "one"])

            mac.desktop.set(try mac.wallpaper("three"), on: b)
            mac.desktop.showNext()
            #expect(mac.shown == ["two", "one"], "Each display moves on by itself")
        }

        @Test func nextNeedsASecondWallpaper() throws {
            let mac = try mac([a], wallpapers: ["only"])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("only"))
            #expect(!mac.desktop.canShowNext)
            mac.desktop.showNext()
            #expect(mac.shown == ["only"])
            #expect(mac.desk.renderers.count == 1, "It doesn't start again")
        }

        @Test func aDeletedWallpaperDisappearsFromTheDesktop() throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("one"))
            mac.desktop.set(try mac.wallpaper("two"), on: b)
            mac.temporary.library.delete(try mac.wallpaper("two"))
            #expect(mac.shown == ["one", "one"], "The display goes back to the shared one")

            try mac.restart()
            #expect(mac.shown == ["one", "one"])
            mac.temporary.library.delete(try mac.wallpaper("one"))
            #expect(mac.shown == [nil, nil])
            #expect(OnScreen.wallpaperWindows.isEmpty, "The system wallpaper is visible again")
        }

        @Test func deletingAnotherWallpaperDoesNotDisturbTheDesktop() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("one"))
            mac.temporary.library.delete(try mac.wallpaper("two"))
            #expect(mac.shown == ["one"])
            #expect(mac.desk.renderers.count == 1)
        }

        @Test(arguments: ["", "not json", #"{"own":{"A":"no uuid"}}"#, #"{"shared":"00000000-0000-0000-0000-00000000000A","own":{}}"#])
        func damagedOrOutdatedSettingsAreIgnored(stored: String) throws {
            let mac = try mac([a])
            mac.defaults.set(stored, forKey: "wallpapers")
            try mac.restart()
            defer { mac.desk.engine.show(nil) }
            #expect(mac.shown == [nil])
            #expect(OnScreen.wallpaperWindows.isEmpty)
            mac.desktop.set(try mac.wallpaper("one"))
            #expect(mac.shown == ["one"])
        }
    }
}
