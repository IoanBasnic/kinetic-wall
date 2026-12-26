import Foundation
import Testing
@testable import KineticWall

@MainActor
struct LockScreenTests {
    private struct Failure: LocalizedError { var errorDescription: String? { "It failed" } }

    private let provider = FakeLockScreenProvider(), defaults = TemporaryDefaults()
    private let display = Display.pretend("a", slot: 0)
    private let earlier = SystemWallpaper.Picture(path: "/before.heic", scaling: 3, allowsClipping: true)
    private let wish = LockScreenWish(wallpapers: PerDisplay(shared: URL(filePath: "/a/a.mov")))

    /// - Parameter brought: Notes the pictures that are brought back.
    private func lockScreen(
        stillPictures: Bool = true, build: String = "1", brought: @escaping @MainActor (SystemWallpaper.Picture) -> Void = { _ in },
        settings: @escaping @MainActor () -> Void = {}
    ) -> LockScreen {
        let service = SystemWallpaper.Service(
            displays: { [display] in [display] }, showsStillPictures: { stillPictures }, picture: { [earlier] _ in earlier },
            set: { [provider] picture, _ in brought(picture); provider.isChosen = false }
        )
        return LockScreen(provider: provider, defaults: defaults, systemWallpaper: SystemWallpaper(defaults: defaults, service: service), build: build, openSettings: settings)
    }

    @Test func isOffUntilTheUserTurnsItOn() async {
        let lockScreen = lockScreen()
        lockScreen.show(wish)
        await lockScreen.finishPreparing()
        #expect(!lockScreen.isOn && lockScreen.status == .off && provider.shown.isEmpty)

        lockScreen.turn(on: true)
        await lockScreen.finishPreparing()
        #expect(lockScreen.status == .waitingForChoice && provider.shown == [wish])
        provider.isChosen = true
        lockScreen.refresh()
        #expect(lockScreen.status == .active)
    }

    @Test func choosingItInSystemSettingsTurnsItOn() async {
        var brought: [SystemWallpaper.Picture] = []
        let lockScreen = lockScreen { brought.append($0) }
        lockScreen.show(wish)
        lockScreen.followChoice()
        #expect(!lockScreen.isOn)
        // macOS tells about every change, also about other wallpapers.
        provider.tell()
        #expect(!lockScreen.isOn)
        provider.isChosen = true
        provider.tell()
        await lockScreen.finishPreparing()
        #expect(lockScreen.isOn && lockScreen.status == .active && provider.shown == [wish])
        #expect(self.lockScreen().isOn, "It is remembered")
        lockScreen.turn(on: false)
        #expect(brought == [earlier], "The earlier wallpaper was noted, although nobody turned it on here")
    }

    @Test func choosingItWhileTheAppIsClosedTurnsItOnAtTheNextStart() async {
        lockScreen().followChoice()
        provider.isChosen = true
        let next = lockScreen()
        next.show(wish)
        next.followChoice()
        await next.finishPreparing()
        #expect(next.status == .active && provider.shown == [wish])
    }

    @Test func staysOffUntilItIsChosenAgain() async {
        let lockScreen = lockScreen(stillPictures: false)
        lockScreen.followChoice()
        lockScreen.turn(on: true)
        provider.isChosen = true
        provider.tell()
        // Only the user can bring back a moving wallpaper of Apple, so macOS shows ours for a while.
        lockScreen.turn(on: false)
        provider.tell()
        #expect(!lockScreen.isOn && lockScreen.needsHand)
        let next = self.lockScreen(stillPictures: false)
        next.followChoice()
        #expect(!next.isOn && next.needsHand, "Also after a restart")

        provider.isChosen = false
        provider.tell()
        #expect(!next.isOn && !next.needsHand)
        provider.isChosen = true
        provider.tell()
        await next.finishPreparing()
        #expect(next.isOn && next.status == .active)
    }

    @Test func theFirstTimeTheUserIsLedThroughSystemSettings() {
        let lockScreen = lockScreen()
        lockScreen.followChoice()
        lockScreen.begin()
        #expect(lockScreen.isGuiding && lockScreen.isOn && lockScreen.status == .waitingForChoice)
        provider.isChosen = true
        provider.tell()
        #expect(lockScreen.isGuiding && lockScreen.status == .active, "The guide says that it is done, and the user closes it")

        lockScreen.isGuiding = false
        lockScreen.begin()
        #expect(!lockScreen.isGuiding, "Once is enough")
    }

    @Test func theGuideAlsoExplainsWhyItCannotWork() {
        provider.obstacle = "Not on this Mac"
        let lockScreen = lockScreen()
        lockScreen.begin()
        #expect(lockScreen.isGuiding && !lockScreen.isOn)
    }

    @Test func anUpdateAsksOnceForTheRestart() {
        let first = lockScreen(build: "1")
        first.followChoice()
        first.begin()
        provider.isChosen = true
        provider.tell()
        #expect(!first.needsRestart, "macOS has just started this version")
        let again = lockScreen(build: "1")
        again.followChoice()
        #expect(!again.needsRestart)

        let updated = lockScreen(build: "2")
        updated.followChoice()
        #expect(updated.needsRestart && provider.restarts == 0, "Only the user can decide that")
        updated.restartService()
        #expect(!updated.needsRestart && provider.restarts == 1)
        let next = lockScreen(build: "2")
        next.followChoice()
        #expect(!next.needsRestart)

        let skipped = lockScreen(build: "3")
        skipped.followChoice()
        skipped.skipRestart()
        let later = lockScreen(build: "3")
        later.followChoice()
        #expect(!skipped.needsRestart && !later.needsRestart && provider.restarts == 1)
    }

    @Test func anUpdateAsksNothingWhileItIsOff() {
        provider.isChosen = false
        for build in ["1", "2"] {
            let lockScreen = lockScreen(build: build)
            lockScreen.followChoice()
            #expect(!lockScreen.needsRestart)
        }
        // Chosen while the app was closed. macOS uses the current version then.
        provider.isChosen = true
        let lockScreen = lockScreen(build: "2")
        lockScreen.followChoice()
        #expect(lockScreen.status == .active && !lockScreen.needsRestart)
    }

    @Test func aRestartThatFailsIsAskedForAgain() {
        provider.isChosen = true
        defaults.set(true, forKey: "showsOnLockScreen")
        let lockScreen = lockScreen(build: "2")
        lockScreen.followChoice()
        #expect(lockScreen.needsRestart)
        provider.problem = Failure()
        lockScreen.restartService()
        #expect(lockScreen.needsRestart && lockScreen.problem == "It failed")
    }

    @Test func anObstacleAlsoPreventsTurningItselfOn() {
        provider.obstacle = "Not on this Mac"
        provider.isChosen = true
        let lockScreen = lockScreen()
        lockScreen.followChoice()
        #expect(!lockScreen.isOn && provider.shown.isEmpty)
    }

    @Test func isRememberedBetweenLaunches() async {
        lockScreen().turn(on: true)
        provider.isChosen = true
        let next = lockScreen()
        #expect(next.isOn && next.status == .active)
        next.show(wish)
        await next.finishPreparing()
        #expect(provider.shown.last == wish)
    }

    @Test func preparesOnlyWhatHasChanged() async {
        let lockScreen = lockScreen()
        lockScreen.turn(on: true)
        await lockScreen.finishPreparing()
        for wish in [wish, wish, LockScreenWish(wallpapers: wish.wallpapers, isPausedByUser: true)] {
            lockScreen.show(wish)
            await lockScreen.finishPreparing()
        }
        #expect(provider.shown.count == 3, "Nothing at first, then the wallpaper, then the pause")
    }

    @Test func turningItOffBringsTheEarlierPictureBack() async {
        var brought: [SystemWallpaper.Picture] = [], settings = 0
        let lockScreen = lockScreen(brought: { brought.append($0) }, settings: { settings += 1 })
        lockScreen.turn(on: true)
        provider.isChosen = true
        lockScreen.refresh()
        lockScreen.turn(on: false)
        #expect(brought == [earlier] && settings == 0)
        #expect(!lockScreen.isOn && !lockScreen.needsHand && lockScreen.status == .off && provider.clears == 1)
        #expect(!defaults.bool(forKey: "showsOnLockScreen"))
    }

    @Test func applesMovingWallpapersHaveToBeChosenByHand() async {
        var settings = 0
        let lockScreen = lockScreen(stillPictures: false, settings: { settings += 1 })
        lockScreen.turn(on: true)
        provider.isChosen = true
        lockScreen.restoreOriginal()
        #expect(settings == 1 && lockScreen.needsHand && !lockScreen.isOn && provider.clears == 1)
        provider.isChosen = false
        lockScreen.refresh()
        #expect(!lockScreen.needsHand, "The user has done it")
    }

    @Test func turningItOffBeforeItWasChosenChangesNothing() {
        var brought = 0, settings = 0
        let lockScreen = lockScreen(brought: { _ in brought += 1 }, settings: { settings += 1 })
        lockScreen.turn(on: true)
        lockScreen.turn(on: false)
        #expect(brought == 0 && settings == 0 && provider.clears == 1)
    }

    /// Otherwise it would note its own wallpaper as the earlier one.
    @Test func theEarlierWallpaperIsNotReplacedByOurOwn() {
        lockScreen().turn(on: true)
        let first = SystemWallpaper(defaults: defaults).original
        provider.isChosen = true
        defaults.set(false, forKey: "showsOnLockScreen")
        lockScreen(stillPictures: false).turn(on: true)
        #expect(first?.pictures == [display.id: earlier] && SystemWallpaper(defaults: defaults).original == first)
    }

    @Test func anObstacleKeepsItOff() async {
        provider.obstacle = "Not on this Mac"
        defaults.set(true, forKey: "showsOnLockScreen")
        let lockScreen = lockScreen()
        lockScreen.show(wish)
        lockScreen.turn(on: true)
        await lockScreen.finishPreparing()
        #expect(lockScreen.obstacle == "Not on this Mac" && lockScreen.status == .off && provider.shown.isEmpty)
    }

    @Test func turningItOffWorksInSpiteOfAnObstacle() {
        lockScreen().turn(on: true)
        (provider.isChosen, provider.obstacle) = (true, "Not on this Mac")
        var brought: [SystemWallpaper.Picture] = []
        let afterAnUpdate = lockScreen(brought: { brought.append($0) })
        #expect(afterAnUpdate.isOn)
        afterAnUpdate.turn(on: false)
        #expect(!afterAnUpdate.isOn && brought == [earlier] && provider.clears == 1)
    }

    @Test func theServiceOfMacOSIsRestartedOnlyWhenAsked() async {
        let lockScreen = lockScreen()
        lockScreen.show(wish)
        lockScreen.turn(on: true)
        await lockScreen.finishPreparing()
        provider.isChosen = true
        lockScreen.restoreOriginal()
        #expect(provider.restarts == 0)
        lockScreen.restartService()
        #expect(provider.restarts == 1 && lockScreen.problem == nil)
        provider.problem = Failure()
        lockScreen.restartService()
        #expect(lockScreen.problem == "It failed")
    }

    @Test func aProblemIsShownAndGoesAwayWithTheNextWallpaper() async {
        provider.problem = Failure()
        let lockScreen = lockScreen()
        lockScreen.show(wish)
        lockScreen.turn(on: true)
        await lockScreen.finishPreparing()
        #expect(lockScreen.problem == "It failed")
        lockScreen.show(wish)
        await lockScreen.finishPreparing()
        #expect(provider.shown.count == 1, "The same is not tried again and again")
        provider.problem = nil
        lockScreen.show(LockScreenWish())
        await lockScreen.finishPreparing()
        #expect(lockScreen.problem == nil)
    }
}
