import AppKit
import QuartzCore
import Testing
@testable import KineticWall

extension OnScreen {
    /// Scenes in real windows, below all others.
    @MainActor
    @Suite(.enabled(if: OnScreen.isVisible, "The Mac must be awake and unlocked"))
    struct SceneRendererTests {
        private let display = Display.pretend("test", slot: 0, size: CGSize(width: 320, height: 180))

        /// Stands in for the pointer. The renderer asks for it before each frame, so it also counts them.
        @MainActor
        private final class PretendPointer {
            var location = CGPoint(x: -100, y: -100)
            private(set) var frames = 0
            func ask() -> CGPoint {
                frames += 1
                return location
            }

            func framesDuring(_ seconds: Double) async throws -> Int {
                let before = frames, start = ContinuousClock.now
                try await Task.sleep(for: .seconds(seconds))
                let passed = start.duration(to: .now) / .seconds(1)
                return Int((Double(frames - before) / passed * seconds).rounded())
            }
        }

        private func showing(
            _ scene: WallpaperScene, _ body: (SceneRenderer, PretendPointer, WallpaperWindow) async throws -> Void
        ) async throws {
            let pointer = PretendPointer(), renderer = SceneRenderer(scene: .success(scene), pointerLocation: pointer.ask)
            let window = WallpaperWindow(frame: display.frame), content = try #require(window.contentView)
            renderer.view.frame = content.bounds
            renderer.view.autoresizingMask = [.width, .height]
            content.addSubview(renderer.view)
            defer { renderer.tearDown(); window.close() }
            try await renderer.prepare()
            window.orderFrontRegardless()
            try await body(renderer, pointer, window)
        }

        @Test(arguments: WallpaperScene.allCases)
        func drawsAsOftenAsItShould(scene: WallpaperScene) async throws {
            try await showing(scene) { renderer, pointer, _ in
                #expect(try await pointer.framesDuring(0.2) == 0, "Paused until the first call")
                for playback in [Playback.full, .reduced] {
                    renderer.setPlayback(playback)
                    try await Task.sleep(for: .milliseconds(150))
                    let frames = try await pointer.framesDuring(0.6), expected = scene.framesPerSecond(playback) * 6 / 10
                    #expect(abs(frames - expected) <= 2, "\(frames) frames instead of \(expected)")
                }
                renderer.setPlayback(.paused)
                try await Task.sleep(for: .milliseconds(100))
                #expect(try await pointer.framesDuring(0.4) == 0)
            }
        }

        /// What the window shows, from 0 to 1 for each pixel.
        private func picture(of window: WallpaperWindow) async throws -> [Double] {
            try await WindowRecorder.brightness(of: window)
        }

        private func difference(_ a: [Double], _ b: [Double]) -> Double {
            zip(a, b).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(max(a.count, 1))
        }

        @Test func whatIsDrawnReachesTheScreen() async throws {
            try await showing(.drift) { renderer, pointer, window in
                let first = try await picture(of: window)
                #expect((first.max() ?? 0) - (first.min() ?? 0) > 0.3, "There is no black moment at the start")
                #expect(difference(try await picture(of: window), first) < 0.0005, "It stands still")
                renderer.setPlayback(.full)
                try await Task.sleep(for: .milliseconds(120))
                #expect(difference(try await picture(of: window), first) < 0.004, "The still picture had the same colors")
                try await Task.sleep(for: .seconds(1))
                let moved = try await picture(of: window)
                #expect(difference(moved, first) > 0.002, "It moves")

                renderer.setPlayback(.paused)
                try await Task.sleep(for: .milliseconds(150))
                let still = try await picture(of: window)
                try await Task.sleep(for: .milliseconds(300))
                #expect(difference(try await picture(of: window), still) < 0.0005)
            }
        }

        @Test func thePointerIsNoticed() async throws {
            try await showing(.drift) { renderer, pointer, window in
                let before = try await picture(of: window)
                // The scene hardly moves by itself in this time.
                pointer.location = CGPoint(x: window.frame.midX, y: window.frame.midY)
                renderer.setPlayback(.full)
                try await Task.sleep(for: .milliseconds(900))
                renderer.setPlayback(.paused)
                #expect(difference(try await picture(of: window), before) > 0.02)
                #expect(window.ignoresMouseEvents, "Clicks still reach the desktop")
            }
        }

        /// While it is paused, the old picture would only be stretched.
        @Test func aNewSizeIsDrawnEvenWhilePaused() async throws {
            try await showing(.fireflies) { renderer, pointer, window in
                let layer = try #require(renderer.view.layer?.sublayers?.lazy.compactMap { $0 as? CAMetalLayer }.first)
                #expect(layer.drawableSize == CGSize(width: 640, height: 360))
                window.setFrame(CGRect(x: 0, y: 0, width: 200, height: 260), display: true)
                #expect(layer.drawableSize == CGSize(width: 400, height: 520))
                try await Task.sleep(for: .milliseconds(200))
                let shown = try await picture(of: window), drawn = SceneMoment(size: SIMD2(400, 520))
                let expected = try await WindowRecorder.brightness(of: #require(SceneGraphics.shared).picture(of: .fireflies, at: drawn))
                #expect(difference(shown, expected) < 0.02, "\(difference(shown, expected))")
                #expect(pointer.frames == 0, "Its time stands still")
            }
        }

        @Test func theEngineShowsScenesAndVideosAlike() async throws {
            let clip = try await Clips.url(for: Clips.small)
            defer { try? FileManager.default.removeItem(at: clip) }
            let engine = WallpaperEngine(
                connectedDisplays: { [display] in [display] }, coveredDisplays: { _, _ in [] }, defaults: TemporaryDefaults(), fadeDuration: 0.3
            )
            defer { engine.show(nil) }
            func layers() -> [String] {
                (OnScreen.wallpaperWindows.first?.contentView?.subviews ?? []).map { "\(type(of: $0))" }
            }
            engine.show(URL(filePath: "/library/rain.scene"))
            try await eventually("The scene appears") { layers() == ["SceneView"] }
            #expect(engine.problem == nil)
            engine.show(clip)
            try await eventually("Both are visible during the fade") { layers().count == 2 }
            try await eventually("The video is left") { layers() == ["PlayerView"] }
            engine.show(URL(filePath: "/library/drift.scene"))
            try await eventually("And back") { layers() == ["SceneView"] }

            engine.show(URL(filePath: "/library/snow.scene"))
            try await eventually("It says why") { engine.problem?.contains("newer version") == true }
            #expect(layers() == ["SceneView"], "The old one stays")
        }

        /// SwiftUI may put a preview into its place only after it is ready.
        @Test func aViewWithoutASizeWaitsForOne() async throws {
            let renderer = SceneRenderer(scene: .success(.drift)), window = WallpaperWindow(frame: display.frame)
            defer { renderer.tearDown(); window.close() }
            try await renderer.prepare()
            window.contentView?.addSubview(renderer.view)
            renderer.view.frame = CGRect(origin: .zero, size: display.frame.size)
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(200))
            let shown = try await picture(of: window)
            #expect((shown.max() ?? 0) - (shown.min() ?? 0) > 0.3)
        }

        @Test func nothingIsLeftBehind() async throws {
            weak var old: SceneRenderer?
            try await showing(.rain) { renderer, _, _ in
                old = renderer
                renderer.setPlayback(.full)
                try await Task.sleep(for: .milliseconds(200))
            }
            try await eventually("The renderer is freed") { old == nil }
        }
    }
}
