import Foundation
import Testing
@testable import KineticWall

extension OnScreen {
    /// Playlists on pretend displays, from the clock to the engine.
    @MainActor
    struct PlaylistPlayerTests {
        private let a = Display.pretend("A", slot: 0)
        private let b = Display.pretend("B", slot: 1)

        private func mac(_ displays: [Display]) throws -> PretendMac {
            try PretendMac(displays: displays, wallpapers: ["one", "two", "three", "four"])
        }

        // MARK: On the desktop

        @Test func aPlaylistMovesOnByItself() async throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Mix", ["two", "one", "four"])
            mac.desktop.set(playlist.choice)
            #expect(mac.shown == ["two"])
            #expect(mac.desktop.displays(with: playlist.choice) == [a])
            #expect(mac.desktop.nextChange(of: playlist) == mac.clock.now + 30 * 60)

            mac.clock.pass(minutes: 29)
            try await Task.sleep(for: .milliseconds(20))
            #expect(mac.shown == ["two"])
            for expected in ["one", "four", "two"] {
                mac.clock.pass(minutes: expected == "one" ? 1 : 30)
                try await eventually("The next wallpaper appears") { mac.shown == [expected] }
                #expect(mac.playing.contains(expected))
            }
            #expect(OnScreen.wallpaperWindows.count == 1)
        }

        @Test func displaysWithTheSamePlaylistStayTogether() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two", "three"], isShuffled: true).choice)
            for _ in 0..<5 {
                let before = mac.shown
                #expect(before[0] == before[1] && before[0] != nil)
                mac.clock.pass(minutes: 30)
                try await eventually("Both move on") { mac.shown != before }
            }
        }

        @Test func everyDisplayCanHaveItsOwnPlaylist() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            let slow = try mac.addPlaylist("Slow", ["one", "two"], rule: .interval(minutes: 60))
            let fast = try mac.addPlaylist("Fast", ["three", "four"], rule: .interval(minutes: 15))
            mac.desktop.set(slow.choice)
            mac.desktop.set(fast.choice, on: b)
            #expect(mac.shown == ["one", "three"])
            mac.clock.pass(minutes: 15)
            try await eventually("Only the fast one moves on") { mac.shown == ["one", "four"] }
            mac.clock.pass(minutes: 15)
            try await eventually("It starts over") { mac.shown == ["one", "three"] }
            mac.clock.pass(minutes: 30)
            try await eventually("Both move on, each at most once") { mac.shown == ["two", "four"] }
        }

        @Test func aPlaylistNextToASingleWallpaper() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("four"))
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two"]).choice, on: b)
            #expect(mac.shown == ["four", "one"])
            mac.clock.pass(minutes: 30)
            try await eventually("Only the playlist moves on") { mac.shown == ["four", "two"] }
            #expect(mac.desk.renderers.count { $0.video.lastPathComponent == "four.mov" } == 2, "Both displays had it at first. It never starts again")
        }

        @Test func nextMovesOnAtOnceAndTheIntervalStartsAnew() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Mix", ["one", "three", "four"])
            mac.desktop.set(try mac.wallpaper("two"))
            mac.desktop.set(playlist.choice, on: b)
            mac.clock.pass(minutes: 20)
            #expect(mac.desktop.canShowNext)
            mac.desktop.showNext()
            #expect(mac.shown == ["three", "three"], "The library's next one, and the playlist's")
            #expect(mac.desktop.nextChange(of: playlist) == mac.clock.now + 30 * 60)
        }

        @Test func aPlaylistWithOneWallpaperHasNoNext() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Single", ["one"])
            mac.desktop.set(playlist.choice)
            #expect(!mac.desktop.canShowNext)
            #expect(mac.desktop.nextChange(of: playlist) == nil)
        }

        @Test func anEmptyPlaylistShowsTheSystemWallpaperUntilSomethingIsAdded() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Empty", [])
            mac.desktop.set(playlist.choice)
            #expect(mac.shown == [nil])
            #expect(OnScreen.wallpaperWindows.isEmpty)
            #expect(!mac.desktop.canShowNext)
            playlist.add([try mac.wallpaper("three")])
            mac.temporary.library.save()
            #expect(mac.shown == ["three"])
        }

        // MARK: Restart

        @Test func afterARestartItContinuesWhereItWas() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.wallpaper("four"))
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two", "three"]).choice, on: b)
            mac.clock.pass(minutes: 30)
            try await eventually("It moves on") { mac.shown == ["four", "two"] }

            mac.clock.jump(to: mac.clock.now + 20 * 60)
            try mac.restart()
            #expect(mac.shown == ["four", "two"])
            #expect(try mac.desktop.nextChange(of: mac.playlist("Mix")) == mac.clock.now + 10 * 60, "The time counts on")
            mac.clock.pass(minutes: 10)
            try await eventually("It moves on in time") { mac.shown == ["four", "three"] }

            mac.clock.jump(to: mac.clock.now + 5 * 86_400)
            try mac.restart()
            #expect(mac.shown == ["four", "one"], "After five days it moves on once")
        }

        @Test func withShuffleTheRoundContinuesAfterARestart() async throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two", "three", "four"], isShuffled: true).choice)
            var seen = [mac.shown[0]]
            for _ in 0..<3 {
                try mac.restart()
                mac.desktop.showNext()
                seen.append(mac.shown[0])
            }
            #expect(Set(seen).count == 4, "None twice: \(seen)")
        }

        @Test(arguments: ["", "not json", #"{"no uuid":{}}"#])
        func damagedPositionsAreIgnored(stored: String) throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.addPlaylist("Mix", ["two", "one"]).choice)
            mac.desktop.showNext()
            mac.defaults.set(stored, forKey: "playlistPositions")
            try mac.restart()
            #expect(mac.shown == ["two"], "It starts from the beginning")
        }

        // MARK: Resting

        @Test func whilePausedNothingChangesByItself() async throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Mix", ["one", "two", "three"])
            mac.desktop.set(playlist.choice)
            mac.desk.engine.togglePause()
            #expect(mac.desktop.nextChange(of: playlist) == nil)
            mac.clock.pass(minutes: 200)
            try await Task.sleep(for: .milliseconds(20))
            #expect(mac.shown == ["one"])

            mac.desktop.showNext()
            #expect(mac.shown == ["two"], "The user can still move on")
            mac.clock.pass(minutes: 10)
            mac.desk.engine.togglePause()
            #expect(mac.shown == ["two"])
            #expect(mac.desktop.nextChange(of: playlist) == mac.clock.now + 20 * 60)

            mac.desk.engine.togglePause()
            mac.clock.pass(minutes: 300)
            mac.desk.engine.togglePause()
            #expect(mac.shown == ["three"], "What was due comes afterwards, once")
        }

        @Test func aPlaylistChosenWhilePausedShowsItsFirstWallpaper() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            mac.desk.engine.togglePause()
            mac.desktop.set(try mac.addPlaylist("Mix", ["three", "two"]).choice)
            #expect(mac.shown == ["three"])
        }

        /// While nobody can see the desktop, loading videos would be a waste.
        @Test(arguments: [
            SystemState(isAsleep: true), SystemState(isDisplayAsleep: true), SystemState(isLocked: true),
            SystemState(isOtherUserActive: true),
        ])
        func afterSleepOrLockItChangesOnce(state: SystemState) async throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Mix", ["one", "two", "three", "four"])
            mac.desktop.set(playlist.choice)
            mac.desk.engine.systemDidChange(to: state)
            mac.clock.pass(minutes: 9 * 60)
            try await Task.sleep(for: .milliseconds(20))
            #expect(mac.shown == ["one"])
            #expect(mac.desk.renderers.count == 1)

            mac.desk.engine.systemDidChange(to: SystemState())
            #expect(mac.shown == ["two"])
            #expect(mac.desk.renderers.count == 2, "Not all that were missed")
            #expect(mac.desktop.nextChange(of: playlist) == mac.clock.now + 30 * 60)
        }

        @Test func aDisplayThatReturnsShowsWhatIsDueNow() async throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Day", ["one", "two"], rule: .timeOfDay)
            playlist.setStart(7 * 60, of: playlist.entries[0])
            playlist.setStart(20 * 60, of: playlist.entries[1])
            mac.temporary.library.save()
            mac.desktop.set(try mac.wallpaper("four"))
            mac.desktop.set(playlist.choice, on: b)
            #expect(mac.shown == ["four", "one"])

            mac.connect([a])
            #expect(mac.desktop.nextChange(of: playlist) == nil, "It is on no display")
            mac.clock.pass(minutes: 12 * 60)
            mac.connect([a, b])
            #expect(mac.shown == ["four", "two"])
        }

        // MARK: Clock and time zone

        @Test func aChangeOfTheTimeZoneIsNoticed() async throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Day", ["one", "two"], rule: .timeOfDay)
            playlist.setStart(7 * 60, of: playlist.entries[0])
            playlist.setStart(20 * 60, of: playlist.entries[1])
            mac.temporary.library.save()
            mac.desktop.set(playlist.choice)
            #expect(mac.shown == ["one"], "It is 10:00 in Bucharest")

            mac.clock.timeZone = try #require(TimeZone(identifier: "America/New_York"))
            NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
            try await eventually("It is 3:00 in New York") { mac.shown == ["two"] }
        }

        @Test func aChangeOfTheClockIsNoticed() async throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Mix", ["one", "two"])
            mac.desktop.set(playlist.choice)
            mac.clock.jump(to: mac.clock.now - 86_400)
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            try await eventually("The next change follows the new time") {
                mac.desktop.nextChange(of: playlist) == mac.clock.now + 30 * 60
            }
            #expect(mac.shown == ["one"])
            mac.clock.jump(to: mac.clock.now + 2 * 86_400)
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            try await eventually("It is overdue") { mac.shown == ["two"] }
        }

        // MARK: Changes to the playlist

        @Test func editingAppliesAtOnce() throws {
            let mac = try mac([a]), library = mac.temporary.library
            defer { mac.desk.engine.show(nil) }
            let playlist = try mac.addPlaylist("Mix", ["one", "two", "three"])
            mac.desktop.set(playlist.choice)
            playlist.remove(playlist.entries[0])
            library.save()
            #expect(mac.shown == ["two"], "The one that followed")

            mac.clock.pass(minutes: 20)
            playlist.rule = .interval(minutes: 15)
            library.save()
            #expect(mac.shown == ["three"], "It is overdue with the shorter interval")
        }

        @Test func deletingAWallpaperMovesThePlaylistOn() throws {
            let mac = try mac([a])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two", "three"]).choice)
            mac.temporary.library.delete(try mac.wallpaper("one"))
            #expect(mac.shown == ["two"])
            mac.temporary.library.delete(try mac.wallpaper("three"))
            #expect(mac.shown == ["two"])
            #expect(!mac.desktop.canShowNext)
        }

        @Test func deletingThePlaylistKeepsItsWallpaper() throws {
            let mac = try mac([a, b])
            defer { mac.desk.engine.show(nil) }
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two", "three"]).choice)
            mac.desktop.showNext()
            mac.temporary.library.delete(try mac.playlist("Mix"))
            #expect(mac.shown == ["two", "two"])
            try mac.restart()
            #expect(mac.shown == ["two", "two"])
        }

        @Test func aMoodPlaylistFollowsTheMoods() throws {
            let mac = try mac([a]), library = mac.temporary.library
            defer { mac.desk.engine.show(nil) }
            let playlist = library.addPlaylist(named: "Calm", mood: .calm)
            mac.desktop.set(playlist.choice)
            #expect(mac.shown == [nil])

            for title in ["two", "four"] { try mac.wallpaper(title).mood = .calm }
            library.save()
            #expect(mac.shown == ["two"])
            mac.desktop.showNext()
            #expect(mac.shown == ["four"])
            try mac.wallpaper("four").mood = .energetic
            library.save()
            #expect(mac.shown == ["two"], "It doesn't fit any more")
        }

        // MARK: Problems

        @Test func aVideoThatCannotBeShownIsNotTriedAgainAllTheTime() async throws {
            let mac = try mac([a]), engine = mac.desk.engine
            defer { engine.show(nil) }
            mac.desk.rendererLoadsAtOnce = false
            mac.desktop.set(try mac.addPlaylist("Mix", ["one", "two"]).choice)
            mac.desk.renderers[0].failLoading(VideoFile.Problem.missing(file: "one.mov"))
            try await eventually("The problem is reported") { engine.problem != nil }
            engine.dismissProblem()
            engine.systemDidChange(to: SystemState(isOnBattery: true))
            engine.systemDidChange(to: SystemState())
            #expect(mac.desk.renderers.count == 1 && engine.problem == nil)
            mac.clock.pass(minutes: 30)
            try await eventually("The playlist goes on") { mac.desk.renderers.last?.video.lastPathComponent == "two.mov" }
        }
    }
}

struct DesktopChoiceTests {
    private let id = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!

    /// Phase 3 stored nothing but identifiers of wallpapers.
    @Test func settingsOfTheFirstVersionStayReadable() throws {
        let stored = #"{"own":{"B":"00000000-0000-0000-0000-00000000000A"},"shared":"00000000-0000-0000-0000-00000000000A"}"#
        let choice = try JSONDecoder().decode(PerDisplay<DesktopChoice>.self, from: Data(stored.utf8))
        #expect(choice == PerDisplay(shared: .wallpaper(id), own: [DisplayID(rawValue: "B"): .wallpaper(id)]))
    }

    @Test func theStoredFormatIsStable() throws {
        let stored = #"["00000000-0000-0000-0000-00000000000A","playlist:00000000-0000-0000-0000-00000000000A"]"#
        #expect(String(decoding: try JSONEncoder().encode([DesktopChoice.wallpaper(id), .playlist(id)]), as: UTF8.self) == stored)
        #expect(try JSONDecoder().decode([DesktopChoice].self, from: Data(stored.utf8)) == [.wallpaper(id), .playlist(id)])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([DesktopChoice].self, from: Data(#"["scene:7"]"#.utf8)) }
    }
}
