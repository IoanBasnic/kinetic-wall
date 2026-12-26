import AppKit
import AVFoundation

/// Makes renderers for videos. Displays that show the same video share one playback.
final class VideoRenderers {
    private struct WeakPlayback { weak var value: VideoPlayback? }
    private var playbacks: [URL: WeakPlayback] = [:]

    func renderer(for video: URL) -> any WallpaperRenderer {
        playbacks = playbacks.filter { $0.value.value != nil }
        if let playback = playbacks[video]?.value, !playback.isOver {
            return VideoRenderer(playback: playback)
        }
        let playback = VideoPlayback(url: video)
        playbacks[video] = WeakPlayback(value: playback)
        return VideoRenderer(playback: playback)
    }
}

/// Shows a video on one display, cropped to fill it.
final class VideoRenderer: WallpaperRenderer {
    var view: NSView { playerView }

    private let playback: VideoPlayback
    private let playerView = PlayerView()

    init(playback: VideoPlayback) {
        self.playback = playback
        playback.setPlayback(.paused, for: self)
        playerView.playerLayer.player = playback.player
    }

    func prepare() async throws {
        try await playback.load()
        try Task.checkCancellation()
        try await waitForFirstFrame()
    }

    func setPlayback(_ playback: Playback) {
        self.playback.setPlayback(playback, for: self)
    }

    func tearDown() {
        playback.leave(self)
        playerView.playerLayer.player = nil
    }

    private func waitForFirstFrame() async throws {
        // Either value can change at any time, so each change only prompts another look at both.
        let (changes, change) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observations = [
            playerView.playerLayer.observe(\.isReadyForDisplay) { _, _ in change.yield() },
            playback.looper?.observe(\.status) { _, _ in change.yield() },
        ]
        defer { observations.forEach { $0?.invalidate() } }
        change.yield()

        for await _ in changes {
            if playerView.playerLayer.isReadyForDisplay { return }
            if playback.looper?.status == .failed {
                throw VideoFile.Problem.unreadable(file: playback.url.lastPathComponent)
            }
        }
        // The stream only ends when the task is cancelled.
        throw CancellationError()
    }
}

/// Uses the player's layer as its own layer, so the picture always has the size of the view.
final class PlayerView: NSView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        playerLayer.videoGravity = .resizeAspectFill
        layerContentsRedrawPolicy = .never
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("PlayerView is only created in code") }

    override func makeBackingLayer() -> CALayer { playerLayer }
}
