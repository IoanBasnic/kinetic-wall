import AppKit
import Testing
@testable import KineticWall

extension OnScreen {
    @MainActor
    struct WallpaperEngineTests {
        private let a = Display.pretend("A", slot: 0)
        private let b = Display.pretend("B", slot: 1)
        private let c = Display.pretend("C", slot: 2)
        private let videos = ["one", "two", "three"].map { URL(filePath: "/\($0).mov") }

        /// Shows the first video on `displays` and waits for the windows.
        private func desk(showing displays: [Display]) async throws -> PretendDesk {
            let desk = PretendDesk(displays: displays)
            desk.engine.show(videos[0])
            try await eventually("Every display shows the wallpaper") { desk.windowsMatchDisplays }
            return desk
        }

        // MARK: Displays

        @Test func opensNoWindowsWithoutAVideo() {
            let desk = PretendDesk(displays: [a, b])
            desk.engine.displaysDidChange()
            desk.engine.systemDidChange(to: SystemState(isOnBattery: true))
            #expect(OnScreen.wallpaperWindows.isEmpty)
        }

        @Test func everyDisplayGetsItsOwnWindowAndRenderer() async throws {
            let desk = try await desk(showing: [a, b, c])
            defer { desk.engine.show(nil) }
            #expect(OnScreen.wallpaperWindows.count == 3)
            #expect(desk.activeRenderers.map(\.video) == [videos[0], videos[0], videos[0]])
            #expect(desk.playbacks == [.full, .full, .full])
        }

        @Test func connectingADisplayAddsAWindow() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            let original = desk.renderers[0]
            desk.displays = [a, b]
            desk.engine.displaysDidChange()
            try await eventually("The new display shows the wallpaper") { desk.windowsMatchDisplays }
            #expect(!original.isTornDown, "The other display must not restart")
            #expect(desk.renderers.count == 2)
        }

        @Test func removingADisplayClosesItsWindow() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.displays = [b]
            desk.engine.displaysDidChange()
            try await eventually("One window is left") { desk.windowsMatchDisplays }
            #expect(desk.activeRenderers.count == 1)
        }

        @Test func rearrangingAndResizingKeepsTheRenderers() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.displays = [.pretend("B", slot: 0), .pretend("A", slot: 1, size: CGSize(width: 36, height: 24))]
            desk.engine.displaysDidChange()
            #expect(desk.windowsMatchDisplays)
            #expect(desk.renderers.count == 2)
            #expect(desk.activeRenderers.count == 2)
        }

        @Test func aWindowMovedByMacOSIsPutBack() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            OnScreen.wallpaperWindows.first?.setFrame(CGRect(x: 90, y: 90, width: 10, height: 10), display: false)
            desk.engine.displaysDidChange()
            #expect(desk.windowsMatchDisplays)
        }

        @Test func manyDisplayChangesLeaveNoStrayWindows() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            let arrangements = [[a, b], [], [c, a], [.pretend("A", slot: 2)], [a, b, c], [b], [], [.pretend("C", slot: 0), b]]
            for round in 0..<5 {
                for arrangement in arrangements {
                    desk.displays = arrangement
                    desk.engine.displaysDidChange()
                    // In some rounds the next change comes before the wallpaper has loaded.
                    if round.isMultiple(of: 2) { try await Task.sleep(for: .milliseconds(2)) }
                }
            }
            try await eventually("One window per display is left") { desk.windowsMatchDisplays }
            #expect(OnScreen.wallpaperWindows.count == 2)
            #expect(desk.activeRenderers.count == 2)
        }

        // MARK: Playback

        @Test func pausingAppliesToEveryDisplayIncludingNewOnes() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.engine.togglePause()
            #expect(desk.engine.isPaused)
            desk.displays = [a, b, c]
            desk.engine.displaysDidChange()
            try await eventually("The new display shows a still picture") { desk.windowsMatchDisplays }
            #expect(desk.playbacks == [.paused, .paused, .paused])
            desk.engine.show(videos[1])
            try await eventually("A new wallpaper doesn't end the pause") { desk.activeRenderers.map(\.video) == [videos[1], videos[1], videos[1]] }
            #expect(desk.playbacks == [.paused, .paused, .paused])

            desk.engine.togglePause()
            #expect(!desk.engine.isPaused)
            #expect(desk.playbacks == [.full, .full, .full])
        }

        @Test func sleepPausesAndWakingResumesOnTheCurrentDisplays() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.engine.systemDidChange(to: SystemState(isAsleep: true))
            #expect(desk.playbacks == [.paused, .paused])
            #expect(!desk.engine.isPaused, "The user did not pause")

            desk.displays = [b, c]
            desk.engine.systemDidChange(to: SystemState())
            desk.engine.displaysDidChange()
            try await eventually("The windows match the displays") { desk.windowsMatchDisplays }
            #expect(desk.playbacks == [.full, .full])
        }

        @Test func wakingDoesNotUndoAPause() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            desk.engine.togglePause()
            desk.engine.systemDidChange(to: SystemState(isAsleep: true))
            desk.engine.systemDidChange(to: SystemState())
            #expect(desk.playbacks == [.paused])
        }

        @Test func onlyTheCoveredDisplayPauses() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.covered = [a.id]
            try await eventually("The covered display pauses") { desk.playbacks == [.paused, .full] }
            desk.covered = []
            try await eventually("It plays again once it can be seen") { desk.playbacks == [.full, .full] }
        }

        @Test func aWallpaperChosenBehindWindowsStartsPaused() async throws {
            let desk = PretendDesk(displays: [a, b])
            defer { desk.engine.show(nil) }
            desk.covered = [b.id]
            desk.engine.show(videos[0])
            #expect(desk.playbacks == [.full, .paused])
        }

        @Test func theBatterySettingAppliesOnlyOnBattery() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            #expect(desk.engine.batteryBehavior == .reduceQuality, "The default")
            #expect(desk.engine.playbackLimit == nil)

            desk.engine.systemDidChange(to: SystemState(isOnBattery: true))
            #expect(desk.playbacks == [.reduced])
            #expect(desk.engine.playbackLimit == PlaybackLimit(playback: .reduced, reason: .battery))

            desk.engine.batteryBehavior = .pause
            #expect(desk.playbacks == [.paused])
            desk.engine.batteryBehavior = .keepPlaying
            #expect(desk.playbacks == [.full])

            desk.engine.batteryBehavior = .pause
            desk.engine.systemDidChange(to: SystemState())
            #expect(desk.playbacks == [.full])
            #expect(desk.engine.playbackLimit == nil)
        }

        @Test func withReducedMotionItStandsStillUnlessTheUserWantsOtherwise() async throws {
            let defaults = TemporaryDefaults(), desk = PretendDesk(displays: [a], defaults: defaults)
            defer { desk.engine.show(nil) }
            desk.engine.show(videos[0])
            desk.engine.systemDidChange(to: SystemState(reducesMotion: true))
            #expect(desk.playbacks == [.paused] && desk.engine.avoidsMotion)
            #expect(desk.engine.playbackLimit?.reason == .reducedMotion)

            var changes = 0
            desk.engine.didChange = { changes += 1 }
            desk.engine.playsDespiteReducedMotion = true
            #expect(desk.playbacks == [.full] && !desk.engine.avoidsMotion && desk.engine.reducesMotion)
            #expect(desk.engine.playbackLimit == nil)
            #expect(changes == 1, "The Lock Screen has to hear about it")
            #expect(PretendDesk(displays: [], defaults: defaults).engine.playsDespiteReducedMotion)

            desk.engine.systemDidChange(to: SystemState(isOnBattery: true, reducesMotion: true))
            #expect(desk.playbacks == [.reduced], "The exception is only about motion")
        }

        @Test func theBatterySettingIsRemembered() {
            let defaults = TemporaryDefaults()
            PretendDesk(displays: [], defaults: defaults).engine.batteryBehavior = .pause
            #expect(PretendDesk(displays: [], defaults: defaults).engine.batteryBehavior == .pause)

            defaults.set("something else", forKey: "batteryBehavior")
            #expect(PretendDesk(displays: [], defaults: defaults).engine.batteryBehavior == .reduceQuality)
        }

        @Test func pausingIsRemembered() {
            let defaults = TemporaryDefaults()
            PretendDesk(displays: [], defaults: defaults).engine.togglePause()
            let restarted = PretendDesk(displays: [], defaults: defaults).engine
            #expect(restarted.isPaused)
            restarted.togglePause()
            #expect(!PretendDesk(displays: [], defaults: defaults).engine.isPaused)
        }

        // MARK: Changing the wallpaper

        @Test func aNewWallpaperReusesTheWindow() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            desk.engine.show(videos[1])
            try await eventually("Only the new wallpaper is left") { desk.activeRenderers.count == 1 }
            #expect(desk.activeRenderers.first?.video == videos[1])
            #expect(OnScreen.wallpaperWindows.count == 1)
        }

        @Test func theSameVideoIsNotLoadedAgain() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.engine.show(videos[0])
            desk.engine.displaysDidChange()
            #expect(desk.renderers.count == 2)
            #expect(desk.activeRenderers.count == 2)
        }

        @Test func theOldWallpaperStaysUntilTheNewOneIsReady() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            desk.rendererLoadsAtOnce = false
            desk.engine.show(videos[1])
            try await Task.sleep(for: .milliseconds(50))
            #expect(desk.activeRenderers.map(\.video) == [videos[0], videos[1]])

            desk.renderers[1].finishLoading()
            try await eventually("The old wallpaper is gone") { desk.renderers[0].isTornDown }
            #expect(!desk.renderers[1].isTornDown)
        }

        @Test func switchingQuicklySkipsWallpapersThatNeverAppeared() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            desk.rendererLoadsAtOnce = false
            for change in 1...10 { desk.engine.show(videos[change % 3]) }
            #expect(desk.renderers.count == 11)
            #expect(desk.activeRenderers.count == 2, "The visible one and the latest one")

            // One that was skipped must not come back when it finishes late.
            desk.renderers[5].finishLoading()
            desk.renderers[10].finishLoading()
            try await eventually("The latest wallpaper is shown") { desk.activeRenderers.count == 1 }
            #expect(desk.activeRenderers.first === desk.renderers[10])
        }

        @Test func aVideoThatFailsLeavesTheOldWallpaperAndSaysWhy() async throws {
            let desk = try await desk(showing: [a])
            defer { desk.engine.show(nil) }
            desk.rendererLoadsAtOnce = false
            desk.engine.show(videos[1])
            desk.renderers[1].failLoading(VideoFile.Problem.unreadable(file: "two.mov"))
            try await eventually("The problem is reported") { desk.engine.problem != nil }
            #expect(desk.engine.problem?.contains("two.mov") == true)
            #expect(desk.activeRenderers.map(\.video) == [videos[0]])

            desk.engine.show(videos[1])
            #expect(desk.engine.problem == nil, "An old message must not stay around")
            #expect(desk.renderers.count == 3, "Choosing it again tries again")
        }

        @Test func removingAllVideosClosesEverything() async throws {
            let desk = try await desk(showing: [a, b])
            desk.engine.show(nil)
            #expect(OnScreen.wallpaperWindows.isEmpty)
            #expect(desk.activeRenderers.isEmpty)
            #expect(!desk.engine.hasWallpaper)
        }

        // MARK: Fading

        /// Shows the first video on `displays` with an engine that fades.
        private func fadingDesk(showing displays: [Display], duration: TimeInterval = 0.3) async throws -> PretendDesk {
            let desk = PretendDesk(displays: displays, fadeDuration: duration)
            desk.engine.show(videos[0])
            try await eventually("Every display shows the wallpaper") { desk.windowsMatchDisplays }
            return desk
        }

        @Test func whileFadingBothPlay() async throws {
            let desk = try await fadingDesk(showing: [a])
            defer { desk.engine.show(nil) }
            #expect(desk.renderers[0].view.alphaValue == 1, "The first one has nothing to fade from")
            desk.rendererLoadsAtOnce = false
            desk.engine.show(videos[1])
            #expect(desk.renderers[1].view.alphaValue == 0, "Invisible until it can be drawn")
            let start = ContinuousClock.now
            desk.renderers[1].finishLoading()
            try await eventually("It fades in") { desk.renderers[1].view.alphaValue > 0 }
            #expect(desk.playbacks == [.full, .full])

            try await eventually("The old one is gone") { desk.renderers[0].isTornDown }
            #expect(start.duration(to: .now) >= .milliseconds(280))
            #expect(!desk.renderers[1].isTornDown && desk.renderers[1].view.superview != nil)
            #expect(desk.renderers[1].view.alphaValue == 1)
            #expect(desk.renderers[0].view.superview == nil)
        }

        @Test func movingOnQuicklyNeverPlaysMoreThanTwo() async throws {
            let desk = try await fadingDesk(showing: [a], duration: 5)
            defer { desk.engine.show(nil) }
            for change in 1...6 {
                desk.engine.show(videos[change % 3])
                try await eventually("It fades in") { desk.renderers[change].view.alphaValue > 0 }
                #expect(desk.activeRenderers.count == 2)
                #expect(desk.activeRenderers.last === desk.renderers[change])
            }
        }

        @Test func aWallpaperNobodySeesChangesWithoutAFade() async throws {
            let desk = try await fadingDesk(showing: [a, b], duration: 5)
            defer { desk.engine.show(nil) }
            desk.covered = [a.id]
            try await eventually("One display is covered") { desk.playbacks == [.paused, .full] }
            desk.engine.show(videos[1])
            try await eventually("Only the visible display fades") { desk.activeRenderers.count == 3 && desk.renderers[0].isTornDown }
            #expect(desk.activeRenderers.map(\.video) == [videos[0], videos[1], videos[1]])
        }

        @Test func aPausedWallpaperChangesWithoutAFade() async throws {
            let desk = try await fadingDesk(showing: [a], duration: 5)
            defer { desk.engine.show(nil) }
            desk.engine.togglePause()
            desk.engine.show(videos[1])
            try await eventually("The old one is gone at once") { desk.activeRenderers.map(\.video) == [videos[1]] }
            #expect(desk.renderers[1].view.alphaValue == 1)
        }

        @Test func pausingDuringAFadeStopsBoth() async throws {
            let desk = try await fadingDesk(showing: [a])
            defer { desk.engine.show(nil) }
            desk.engine.show(videos[1])
            try await eventually("It fades") { desk.renderers[1].view.alphaValue > 0 }
            desk.engine.togglePause()
            #expect(desk.playbacks == [.paused, .paused])
            try await eventually("The fade still ends") { desk.activeRenderers.count == 1 }
        }

        @Test func aDisplayRemovedDuringAFadeLeavesNothingBehind() async throws {
            let desk = try await fadingDesk(showing: [a, b])
            defer { desk.engine.show(nil) }
            desk.engine.show(videos[1])
            try await eventually("Both fade") { desk.renderers.count == 4 && desk.renderers[3].view.alphaValue > 0 }
            desk.displays = [b]
            desk.engine.displaysDidChange()
            #expect(desk.activeRenderers.count == 2)
            try await eventually("One is left on the other display") { desk.activeRenderers.map(\.video) == [videos[1]] }
            desk.engine.show(nil)
            #expect(desk.activeRenderers.isEmpty)
        }

        // MARK: Different wallpapers

        @Test func everyDisplayCanShowADifferentVideo() async throws {
            let desk = PretendDesk(displays: [a, b, c])
            defer { desk.engine.show(nil) }
            desk.engine.show(PerDisplay(shared: videos[0], own: [b.id: videos[1]]))
            try await eventually("Every display shows a wallpaper") { desk.windowsMatchDisplays }
            #expect(desk.activeRenderers.map(\.video) == [videos[0], videos[1], videos[0]])
        }

        @Test func changingOneDisplayLeavesTheOthersAlone() async throws {
            let desk = try await desk(showing: [a, b])
            defer { desk.engine.show(nil) }
            let first = desk.renderers[0]
            desk.engine.show(PerDisplay(shared: videos[0], own: [b.id: videos[2]]))
            try await eventually("The other display changes") { desk.activeRenderers.map(\.video) == [videos[0], videos[2]] }
            #expect(!first.isTornDown)
            #expect(desk.renderers.count == 3)
        }

        @Test func aDisplayWithoutAWallpaperHasNoWindow() async throws {
            let desk = PretendDesk(displays: [a, b])
            defer { desk.engine.show(nil) }
            desk.engine.show(PerDisplay(own: [b.id: videos[1]]))
            try await eventually("One display shows a wallpaper") { desk.windowsMatch([b]) }
            #expect(desk.engine.hasWallpaper)
            #expect(desk.engine.displays == [a, b], "Both can still be chosen")

            desk.displays = [a]
            desk.engine.displaysDidChange()
            #expect(OnScreen.wallpaperWindows.isEmpty)
            #expect(!desk.engine.hasWallpaper)

            desk.displays = [b]
            desk.engine.displaysDidChange()
            try await eventually("It returns with its wallpaper") { desk.windowsMatchDisplays }
            #expect(desk.activeRenderers.map(\.video) == [videos[1]])
        }
    }
}
