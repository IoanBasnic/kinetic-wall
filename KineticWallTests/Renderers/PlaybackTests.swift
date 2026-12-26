import AppKit
import Testing
@testable import KineticWall

extension OnScreen {
    /// Plays real clips and records what the wallpaper window shows.
    @MainActor
    @Suite(.enabled(if: OnScreen.isVisible, "The Mac must be awake and unlocked"))
    struct PlaybackTests {
        private let display = Display.pretend("test", slot: 0, size: CGSize(width: 320, height: 180))

        /// An engine that plays even if other windows cover the test window.
        private func engine(
            showing displays: [Display], fadeDuration: TimeInterval = 0,
            makeRenderer: @escaping @MainActor (URL) -> any WallpaperRenderer = VideoRenderers().renderer
        ) -> WallpaperEngine {
            WallpaperEngine(
                connectedDisplays: { displays }, coveredDisplays: { _, _ in [] }, makeRenderer: makeRenderer, defaults: TemporaryDefaults(),
                fadeDuration: fadeDuration
            )
        }

        /// Runs `body` with an engine that shows the first of `clips`, the window it uses, and the files.
        private func showing(
            _ clips: [TestVideo], fadeDuration: TimeInterval = 0, _ body: (WallpaperEngine, WallpaperWindow, [URL]) async throws -> Void
        ) async throws {
            var urls: [URL] = []
            defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
            for clip in clips { urls.append(try await Clips.url(for: clip)) }

            let engine = engine(showing: [display], fadeDuration: fadeDuration)
            defer { engine.show(nil) }
            engine.show(urls[0])
            try await eventually("The wallpaper appears") { !OnScreen.wallpaperWindows.isEmpty }
            try await body(engine, try #require(OnScreen.wallpaperWindows.first), urls)
        }

        /// The way from the user's video over the Creator to the desktop.
        @Test func aWallpaperFromTheCreatorLoopsWithoutAGap() async throws {
            let clip = TestVideo(size: Clips.small.size, frameCount: 90), original = try await Clips.url(for: clip)
            let result = original.deletingPathExtension().appendingPathExtension("result.mov")
            defer { for file in [original, result] { try? FileManager.default.removeItem(at: file) } }
            let edit = VideoEdit(start: 1, end: 2), details = try await VideoFile.details(of: original)
            try await VideoExport.write(try await .finished(edit, of: original, details: details), to: result) { _ in }

            let engine = engine(showing: [display])
            defer { engine.show(nil) }
            engine.show(result)
            try await eventually("The wallpaper appears") { !OnScreen.wallpaperWindows.isEmpty }
            let frames = try await WindowRecorder.record(try #require(OnScreen.wallpaperWindows.first), showing: clip, for: .seconds(2.5))
            #expect(frames.allSatisfy { (30...59).contains($0.number ?? -1) }, "\(frames.map(\.number))")
            let loops = zip(frames, frames.dropFirst()).filter { $1.number == 30 }
            #expect(!loops.isEmpty && loops.allSatisfy { $0.0.number == 59 && $0.1.shownAt - $0.0.shownAt < 0.051 })
        }

        @Test func loopsWithoutAVisibleGap() async throws {
            let clip = Clips.small
            try await showing([clip]) { _, window, _ in
                let frames = try await WindowRecorder.record(window, showing: clip, for: .seconds(4.5))
                #expect(frames.allSatisfy { $0.number != nil }, "The window was blank at some point")

                let steps = zip(frames, frames.dropFirst())
                let loops = steps.filter { $1.number == 0 }
                try #require(loops.count >= 3, "Only \(loops.count) loops in \(frames.count) frames: \(frames.map(\.number))")
                #expect(loops.allSatisfy { $0.0.number == clip.frameCount - 1 }, "The end of the clip was cut off")
                // A frame lasts 33 ms. One extra refresh of a 60 Hz display is within the measuring error.
                let longestWait = loops.map { $0.1.shownAt - $0.0.shownAt }.max() ?? .infinity
                #expect(longestWait < 0.051, "The picture stood still for \(longestWait) s at the loop point")
            }
        }

        @Test func reducedQualityShowsHalfTheFramesWithoutInterruption() async throws {
            let clip = TestVideo(size: Clips.small.size, frameCount: 300)
            try await showing([clip]) { engine, window, _ in
                let recording = Task { try await WindowRecorder.record(window, showing: clip, for: .seconds(3)) }
                try await Task.sleep(for: .seconds(1))
                engine.systemDidChange(to: SystemState(isOnBattery: true))
                try await Task.sleep(for: .seconds(1))
                engine.systemDidChange(to: SystemState())
                let frames = try await recording.value

                let numbers = frames.compactMap(\.number)
                #expect(numbers.count == frames.count, "The window was blank at some point")
                let steps = zip(numbers, numbers.dropFirst()).map { $1 - $0 }
                // Reduced quality shows even frames only, so a change can repeat the one before.
                #expect(steps.allSatisfy { (-1...4).contains($0) }, "The video jumped: \(numbers)")
                #expect(steps.count { $0 == 2 } >= 10, "Every second frame is left out: \(steps)")
                #expect(steps.count { $0 == 1 } >= 40, "All frames are shown before and after: \(steps)")
                let longestWait = zip(frames, frames.dropFirst()).map { $1.shownAt - $0.shownAt }.max() ?? .infinity
                #expect(longestWait < 0.25, "The picture stood still for \(longestWait) s")
            }
        }

        @Test func pausingStopsThePictureAndResumingContinuesIt() async throws {
            let clip = TestVideo(size: Clips.small.size, frameCount: 300)
            try await showing([clip]) { engine, window, _ in
                try await Task.sleep(for: .milliseconds(300))
                engine.togglePause()
                // The last frames may still be on their way to the screen.
                try await Task.sleep(for: .milliseconds(200))
                let paused = try await WindowRecorder.record(window, showing: clip, for: .milliseconds(700))
                #expect(Set(paused.map(\.number)).count == 1, "The picture moved while paused")

                engine.togglePause()
                let resumed = try await WindowRecorder.record(window, showing: clip, for: .milliseconds(700))
                #expect(resumed.count > 10)
                if let stopped = paused.last?.number, let continued = resumed.first?.number {
                    #expect((stopped...stopped + 30).contains(continued), "Playback jumped from \(stopped) to \(continued)")
                }
            }
        }

        @Test func switchingNeverShowsAnEmptyWindow() async throws {
            let first = TestVideo(size: Clips.small.size, frameCount: 300)
            let second = TestVideo(size: Clips.small.size, frameCount: 300, firstFrameNumber: 1000)
            try await showing([first, second]) { engine, window, urls in
                let recording = Task { try await WindowRecorder.record(window, showing: first, for: .seconds(1.5)) }
                try await Task.sleep(for: .milliseconds(700))
                engine.show(urls[1])
                let numbers = try await recording.value.map(\.number)
                #expect(!numbers.contains(nil), "The window was blank at some point")
                #expect(numbers.contains { $0 ?? 0 < 1000 })
                #expect(numbers.contains { $0 ?? 0 >= 1000 }, "The second clip never appeared")
            }
        }

        @Test func oneWallpaperFadesIntoTheOther() async throws {
            let red = SIMD3(0.8, 0.1, 0.1), blue = SIMD3(0.1, 0.2, 0.8)
            func clip(_ color: SIMD3<Double>) -> TestVideo {
                TestVideo(size: Clips.small.size, frameCount: 300, background: CGColor(red: color.x, green: color.y, blue: color.z, alpha: 1))
            }
            try await showing([clip(red), clip(blue)], fadeDuration: 0.6) { engine, window, urls in
                let recording = Task { try await WindowRecorder.record(window, showing: clip(red), for: .seconds(2)) }
                try await Task.sleep(for: .milliseconds(700))
                engine.show(urls[1])
                let frames = try await recording.value, first = try #require(frames.first).background, last = try #require(frames.last).background
                // Colors change a little on their way through video and screen.
                #expect(first.x > 0.6 && first.z < 0.3 && last.z > 0.6 && last.x < 0.3, "From \(first) to \(last)")

                /// How far the fade is, from 0 to 1, and how far the color is away from any mix of both.
                func fade(_ color: SIMD3<Double>) -> (progress: Double, error: Double) {
                    let way = last - first, progress = ((color - first) * way).sum() / (way * way).sum()
                    let difference = color - (first + way * progress)
                    return (progress, (difference * difference).sum().squareRoot())
                }
                let fades = frames.map { fade($0.background) }
                #expect(fades.allSatisfy { $0.error < 0.05 }, "Nothing but a mix of both is ever visible: \(fades.map(\.error).max() ?? 0)")
                #expect(zip(fades, fades.dropFirst()).allSatisfy { $1.progress >= $0.progress - 0.03 }, "It never goes back")
                let middle = zip(frames, fades).filter { (0.05..<0.95).contains($1.progress) }.map(\.0.shownAt)
                #expect(middle.count >= 15, "Only \(middle.count) steps")
                let duration = (middle.last ?? 0) - (middle.first ?? 0)
                #expect((0.25..<0.7).contains(duration), "It took \(duration) s")
            }
        }

        @Test func aWallpaperChangedWhilePausedShowsAStillPicture() async throws {
            let first = Clips.small
            let second = TestVideo(size: Clips.small.size, frameCount: 300, firstFrameNumber: 1000)
            try await showing([first, second]) { engine, window, urls in
                engine.togglePause()
                engine.show(urls[1])
                try await Task.sleep(for: .milliseconds(500))
                let frames = try await WindowRecorder.record(window, showing: second, for: .milliseconds(500))
                #expect(Set(frames.map(\.number)) == [1000])
            }
        }

        /// Every renderer holds a player. One that is never freed keeps its video in memory.
        @Test func hundredChangesFreeEveryRenderer() async throws {
            var urls: [URL] = []
            defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
            for _ in 0..<2 { urls.append(try await Clips.url(for: Clips.small)) }

            let factory = VideoRenderers()
            let renderers = NSHashTable<AnyObject>.weakObjects()
            var created = 0
            let engine = engine(showing: [display]) { url in
                let renderer = factory.renderer(for: url)
                renderers.add(renderer)
                created += 1
                return renderer
            }
            engine.show(urls[0])
            for change in 1...100 {
                // Half of the changes come before the previous wallpaper has appeared.
                if change.isMultiple(of: 2) { try await Task.sleep(for: .milliseconds(30)) }
                engine.show(urls[change % 2])
            }
            #expect(created == 101)
            try await eventually("Only the visible renderer is left") { renderers.allObjects.count == 1 }

            engine.show(nil)
            try await eventually("No renderer is left") { renderers.allObjects.isEmpty }
        }
    }
}
