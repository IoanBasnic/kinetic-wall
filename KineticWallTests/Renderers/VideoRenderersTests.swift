import AppKit
import AVFoundation
import Testing
@testable import KineticWall

@MainActor
struct VideoRenderersTests {
    private let renderers = VideoRenderers()

    /// The player behind a renderer.
    private func player(of renderer: any WallpaperRenderer) throws -> AVPlayer {
        try #require((renderer.view.layer as? AVPlayerLayer)?.player)
    }

    /// Runs `body` with a clip that is deleted afterwards.
    private func withClip(_ body: (URL) async throws -> Void) async throws {
        let url = try await Clips.url(for: Clips.small)
        defer { try? FileManager.default.removeItem(at: url) }
        try await body(url)
    }

    @Test func displaysWithTheSameVideoShareAPlayer() throws {
        let video = URL(filePath: "/one.mov")
        let first = renderers.renderer(for: video), second = renderers.renderer(for: video)
        let other = renderers.renderer(for: URL(filePath: "/two.mov"))
        #expect(try player(of: first) === player(of: second))
        #expect(try player(of: first) !== player(of: other))
    }

    @Test func aSharedPlayerDoesWhatTheMostDemandingDisplayNeeds() async throws {
        try await withClip { url in
            let first = renderers.renderer(for: url), second = renderers.renderer(for: url)
            defer { first.tearDown(); second.tearDown() }
            let player = try player(of: first)
            func showsFewerFrames() -> Bool { player.currentItem?.videoComposition != nil }
            try await first.prepare()
            #expect(player.rate == 0, "Nobody asked to play yet")

            first.setPlayback(.reduced)
            try await eventually("Plays with fewer frames") { player.rate == 1 && showsFewerFrames() }
            second.setPlayback(.full)
            try await eventually("Plays with all frames") { player.rate == 1 && !showsFewerFrames() }
            second.setPlayback(.paused)
            try await eventually("Plays with fewer frames again") { player.rate == 1 && showsFewerFrames() }
            first.setPlayback(.paused)
            #expect(player.rate == 0)
        }
    }

    @Test func canStartInReducedQuality() async throws {
        try await withClip { url in
            let renderer = renderers.renderer(for: url)
            defer { renderer.tearDown() }
            renderer.setPlayback(.reduced)
            try await renderer.prepare()
            let player = try player(of: renderer)
            try await eventually("Plays with fewer frames") { player.rate == 1 && player.currentItem?.videoComposition != nil }
            let start = player.currentTime()
            try await eventually("The video moves") { player.currentTime() > start }
        }
    }

    /// Changing the quality stops the player for a moment. It must end up in the last state asked for.
    @Test func quickChangesEndInTheRightState() async throws {
        try await withClip { url in
            let renderer = renderers.renderer(for: url)
            defer { renderer.tearDown() }
            let player = try player(of: renderer)
            try await renderer.prepare()
            for _ in 0..<10 {
                for playback in [Playback.full, .reduced, .paused, .reduced, .full, .reduced] { renderer.setPlayback(playback) }
                renderer.setPlayback(.paused)
                try await Task.sleep(for: .milliseconds(30))
                #expect(player.rate == 0, "Started although it was paused last")
                renderer.setPlayback(.reduced)
                renderer.setPlayback(.full)
                try await eventually("Plays with all frames") { player.rate == 1 && player.currentItem?.videoComposition == nil }
            }
        }
    }

    @Test func thePlayerStopsWithTheLastDisplay() async throws {
        try await withClip { url in
            let first = renderers.renderer(for: url), second = renderers.renderer(for: url)
            let player = try player(of: first)
            first.setPlayback(.full)
            second.setPlayback(.full)
            try await first.prepare()
            try await second.prepare()

            first.tearDown()
            #expect(player.rate == 1, "The other display still needs it")
            second.tearDown()
            #expect(player.rate == 0)
            #expect(player.currentItem == nil)

            let later = renderers.renderer(for: url)
            defer { later.tearDown() }
            #expect(try self.player(of: later) !== player, "A finished player must not be reused")
        }
    }

    /// Unplugging a display must not stop the video that another display is waiting for.
    @Test func oneDisplayLeavingDoesNotCancelLoadingForTheOthers() async throws {
        try await withClip { url in
            let first = renderers.renderer(for: url), second = renderers.renderer(for: url)
            defer { second.tearDown() }
            let loading = Task { try await first.prepare() }
            await Task.yield()
            loading.cancel()
            first.tearDown()
            try await second.prepare()
            second.setPlayback(.full)
            #expect(try player(of: second).rate == 1)
        }
    }
}
