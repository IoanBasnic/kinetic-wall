import AppKit
import IOSurface
import Testing
@testable import KineticWall

extension OnScreen {
    /// Lets the stand-in for macOS's agent ask the extension's code, and records what its surfaces show.
    @MainActor
    @Suite(.enabled(if: OnScreen.isVisible, "The Mac must be awake and unlocked"))
    struct LockScreenSurfacesTests {
        /// What the surfaces find on this pretend Mac.
        @MainActor private final class Mac {
            var power = SystemState()
            var isDisplayOn = true
            var now = ContinuousClock.now
            /// How long a stopped video stays on its picture. Shorter than in the app, so that the tests are quick.
            let closingDelay: Duration
            let root = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            var folder: LockScreenFolder { LockScreenFolder(url: root.appending(path: "LockScreen", directoryHint: .isDirectory)) }
            private(set) lazy var surfaces = LockScreenSurfaces(
                folder: folder, power: { [unowned self] in power }, isDisplayOn: { [unowned self] _ in isDisplayOn },
                now: { [unowned self] in now }, closingDelay: closingDelay
            )

            init(closingDelay: Duration) { self.closingDelay = closingDelay }

            /// Prepares a clip as the app does, and returns its place in the pretend library.
            func prepare(_ clip: TestVideo, change: (inout LockScreenWish) -> Void = { _ in }) async throws {
                let library = root.appending(path: UUID().uuidString, directoryHint: .isDirectory), file = library.appending(path: "clip.mov")
                try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
                try await clip.write(to: file)
                var wish = LockScreenWish(wallpapers: PerDisplay(shared: file))
                change(&wish)
                let preparation = LockScreenPreparation(folder: folder, displaySize: PretendAgent.size)
                try folder.write(try await preparation.prepare(wish))
            }
        }

        private func withAgent(
            _ clip: TestVideo?, closingDelay: Duration = .milliseconds(300), _ body: (PretendAgent, Mac) async throws -> Void
        ) async throws {
            let mac = Mac(closingDelay: closingDelay)
            defer { try? FileManager.default.removeItem(at: mac.root) }
            if let clip { try await mac.prepare(clip) }
            let agent = try PretendAgent(surfaces: mac.surfaces)
            defer { agent.leave() }
            try await body(agent, mac)
        }

        private func numbers(_ window: NSWindow, _ clip: TestVideo, _ duration: Duration) async throws -> [Int?] {
            try await WindowRecorder.record(window, showing: clip, for: duration).map(\.number)
        }

        @Test func everyQuestionGetsAnAnswer() async throws {
            try await withAgent(Clips.small) { agent, _ in
                let silent = await agent.askTheRest()
                #expect(silent == [], "\(silent)")
                let groups = WallpaperInterface.value("groups", in: try await agent.settings()) as? [Any]
                #expect(groups?.count == 1 && WallpaperInterface.value("localizedName", in: groups?.first) as? String == "KineticWall")
                let place = UUID()
                _ = try await agent.surface(for: place)
                try await agent.invalidate(place)
            }
        }

        @Test func theDesktopGetsAStillPicture() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, mac in
                let place = UUID(), number = try await agent.surface(for: place), window = try agent.window(showing: number)
                try await Task.sleep(for: .milliseconds(200))
                #expect(Set(try await numbers(window, clip, .milliseconds(500))) == [0], "The first frame, and nothing moves")
                #expect(try await agent.surface(for: place) == number, "The same place keeps its surface")
                #expect(try await agent.surface(for: UUID()) != number)
                let surface = try #require(await mac.surfaces.surface(for: Place(id: nil, request: nil)))
                #expect(await surface.player.picturesHandedOver == 0, "Nothing is decoded")
            }
        }

        @Test func theVideoPlaysWhileLockedAndLoopsWithoutAGap() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, _ in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                let frames = try await WindowRecorder.record(window, showing: clip, for: .seconds(4))
                #expect(frames.allSatisfy { $0.number != nil }, "The Lock Screen was blank at some point: \(frames.map(\.number))")
                let steps = zip(frames, frames.dropFirst())
                // The change from the still picture to the first frame is not a loop.
                let loops = steps.filter { $1.number == 0 && $0.number != 0 }
                try #require(loops.count >= 2, "Only \(loops.count) loops in \(frames.count) frames: \(frames.map(\.number))")
                #expect(loops.allSatisfy { $0.0.number == clip.frameCount - 1 }, "The end of the clip was cut off: \(frames.map(\.number))")
                let longestWait = loops.map { $0.1.shownAt - $0.0.shownAt }.max() ?? .infinity
                #expect(longestWait < 0.051, "The picture stood still for \(longestWait) s at the loop point")
                let jumps = steps.filter { ($0.number ?? 0) + 1 != $1.number && $1.number != 0 && $0.number != $1.number }
                #expect(jumps.count <= 1, "Frames are missing: \(frames.map(\.number))")
            }
        }

        @Test func aLockedMacStartsWithTheStillPictureAtOnce() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, _ in
                let window = try agent.window(showing: try await agent.surface(for: UUID(), .locked))
                let numbers = try await numbers(window, clip, .seconds(1))
                #expect(numbers.allSatisfy { $0 != nil } && Set(numbers).count > 20, "\(numbers)")
            }
        }

        @Test func unlockingStopsTheVideoAndReturnsToTheStillPicture() async throws {
            let clip = TestVideo(size: Clips.small.size, frameCount: 300)
            try await withAgent(clip, closingDelay: .seconds(1)) { agent, _ in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(900))
                try await agent.update(place, .desktop)
                try await Task.sleep(for: .milliseconds(120))
                let stopped = Set(try await numbers(window, clip, .milliseconds(80)))
                #expect(stopped.count == 1 && stopped != [0] && stopped != [nil], "It stays on its last picture for a moment: \(stopped)")
                try await Task.sleep(for: .milliseconds(1100))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))) == [0])

                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                #expect(Set(try await numbers(window, clip, .milliseconds(400))).count > 5, "It plays again the next time")
            }
        }

        @Test func aDarkDisplayStopsTheVideo() async throws {
            let clip = TestVideo(size: Clips.small.size, frameCount: 300)
            try await withAgent(clip, closingDelay: .seconds(5)) { agent, mac in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(500))
                try await agent.update(place, .locked, isSuspended: true)
                try await Task.sleep(for: .milliseconds(100))
                #expect(Set(try await numbers(window, clip, .milliseconds(150))).count == 1)
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(200))
                #expect(Set(try await numbers(window, clip, .milliseconds(400))).count > 5)

                // A display that is switched off by its button is noticed within a second.
                mac.isDisplayOn = false
                try await Task.sleep(for: .milliseconds(1300))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))).count == 1)
            }
        }

        @Test func onBatteryItFollowsTheSetting() async throws {
            let clip = TestVideo(size: Clips.small.size, frameCount: 300)
            try await withAgent(clip) { agent, mac in
                mac.power.isOnBattery = true
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                let shown = try await numbers(window, clip, .seconds(1)).compactMap(\.self)
                #expect(shown.count > 10 && shown.allSatisfy { $0.isMultiple(of: 2) }, "Every second frame: \(shown)")
            }
        }

        @Test func aPauseByTheUserAlsoCountsHere() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, mac in
                try await mac.prepare(clip) { $0.isPausedByUser = true }
                mac.surfaces.contentDidChange()
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(200))
                #expect(Set(try await numbers(window, clip, .milliseconds(400))) == [0])
            }
        }

        @Test func withReducedMotionItIsAStillPicture() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, mac in
                mac.power.reducesMotion = true
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))) == [0])
                try await mac.prepare(clip) { $0.playsDespiteReducedMotion = true }
                mac.surfaces.contentDidChange()
                try await Task.sleep(for: .milliseconds(400))
                #expect(Set(try await numbers(window, clip, .milliseconds(400))).count > 5, "The user made an exception")
            }
        }

        @Test func aNewWallpaperReplacesTheOldOne() async throws {
            var next = Clips.small
            next.firstFrameNumber = 100
            try await withAgent(Clips.small) { agent, mac in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await Task.sleep(for: .milliseconds(150))
                #expect(Set(try await numbers(window, Clips.small, .milliseconds(200))) == [0])
                try await mac.prepare(next)
                mac.surfaces.contentDidChange()
                try await Task.sleep(for: .milliseconds(300))
                #expect(Set(try await numbers(window, next, .milliseconds(200))) == [100])
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                #expect(try await numbers(window, next, .milliseconds(500)).allSatisfy { (100..<130).contains($0 ?? -1) })
            }
        }

        /// macOS freezes the extension while the Mac is in use, so the signal of the app can come late.
        @Test func lockingLooksForANewWallpaper() async throws {
            var next = Clips.small
            next.firstFrameNumber = 100
            try await withAgent(Clips.small) { agent, mac in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await mac.prepare(next)
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(400))
                #expect(try await numbers(window, next, .milliseconds(500)).allSatisfy { (100..<130).contains($0 ?? -1) })
            }
        }

        /// Large pictures take longer to read. The one that was asked for last has to win anyway.
        @Test func theLatestOfTwoQuickChangesWins() async throws {
            var large = TestVideo(size: CGSize(width: 3840, height: 2160), frameCount: 2), latest = Clips.small
            (large.firstFrameNumber, latest.firstFrameNumber) = (200, 100)
            try await withAgent(large) { agent, mac in
                let first = try #require(try mac.folder.read())
                try await mac.prepare(latest)
                let second = try #require(try mac.folder.read())
                try mac.folder.write(LockScreenContent())
                let window = try agent.window(showing: try await agent.surface(for: UUID()))
                for content in [first, second] {
                    try mac.folder.write(content)
                    mac.surfaces.contentDidChange()
                    // Lets it begin to read the picture.
                    await Task.yield()
                }
                try await Task.sleep(for: .milliseconds(700))
                #expect(Set(try await numbers(window, latest, .milliseconds(200))) == [100])
            }
        }

        @Test func afterHalfAnHourItRests() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, mac in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))).count > 3)
                mac.now += LockScreenSurfaces.longestPlayback + .seconds(1)
                try await Task.sleep(for: .milliseconds(1700))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))) == [0])
                // Someone wakes the display, still locked.
                try await agent.update(place, .locked, isSuspended: true)
                mac.now += .seconds(8 * 60 * 60)
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))).count > 3, "It plays for whoever returns")
            }
        }

        /// It is tried again with the next lock, because the reason can be over by then.
        @Test func aDamagedVideoLeavesTheStillPicture() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, mac in
                let video = mac.folder.file(try #require(try mac.folder.read()?.shared?.video)), intact = try Data(contentsOf: video)
                try Data("not a video".utf8).write(to: video)
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place))
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(500))
                #expect(Set(try await numbers(window, clip, .milliseconds(300))) == [0])

                try intact.write(to: video)
                try await agent.update(place, .desktop)
                try await agent.update(place, .locked)
                try await Task.sleep(for: .milliseconds(300))
                #expect(Set(try await numbers(window, clip, .milliseconds(400))).count > 5)
            }
        }

        @Test func withoutAnythingPreparedThereIsAPlaceholder() async throws {
            try await withAgent(nil) { agent, _ in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place, .locked))
                try await Task.sleep(for: .milliseconds(200))
                let brightness = try await WindowRecorder.brightness(of: window)
                #expect((brightness.min() ?? 0) > 0.03 && Set(brightness).count > 10, "A transition between two blues")
                #expect(try await agent.stillPicture(of: place).width == 960)
            }
        }

        @Test func theStillPictureArrivesWithItsContent() async throws {
            try await withAgent(Clips.small) { agent, _ in
                let place = UUID()
                _ = try await agent.surface(for: place)
                let picture = try await agent.stillPicture(of: place)
                #expect(picture.width == 640 && picture.height == 360)
                picture.lock(options: .readOnly, seed: nil)
                defer { picture.unlock(options: .readOnly, seed: nil) }
                let pixel = picture.baseAddress.load(fromByteOffset: 4 * 5 + picture.bytesPerRow * 5, as: UInt32.self)
                #expect(pixel & 0xFF > 0x40, "The background of the clip is blue")
            }
        }

        @Test func theSizeFollowsTheDisplay() async throws {
            let clip = Clips.small
            try await withAgent(clip) { agent, _ in
                let place = UUID(), window = try agent.window(showing: try await agent.surface(for: place, size: CGSize(width: 160, height: 90)))
                try await Task.sleep(for: .milliseconds(150))
                #expect(try await numbers(window, clip, .milliseconds(100)).last == .some(nil), "Too small to be read")
                try await agent.update(place, .desktop)
                try await Task.sleep(for: .milliseconds(150))
                #expect(Set(try await numbers(window, clip, .milliseconds(100))) == [0])
            }
        }
    }
}
