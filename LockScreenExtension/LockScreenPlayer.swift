import AVFoundation
import OSLog

/// Shows a still picture, or plays a video in a loop, on a layer that macOS shows on the Lock Screen.
///
/// `AVPlayer` shows nothing there and reports no error. So this hands the pictures to the layer itself. The
/// layer decodes them and shows each at its time. It never gets more than it asks for, and never more than a second
/// in advance: if a display is switched off, pictures that nobody takes could otherwise fill up the memory.
actor LockScreenPlayer {
    /// What should be visible.
    struct Scene: Equatable, Sendable {
        var still: LockScreenPicture
        /// Nil closes the video and shows the still picture. A paused video stays open, on its current picture.
        var video: URL?
        var playback = Playback.paused
    }

    nonisolated let unownedExecutor: UnownedSerialExecutor
    private let queue: DispatchSerialQueue
    private let renderer: AVSampleBufferVideoRenderer
    /// Says which picture is due. It stands still while the playback is paused.
    private let clock: CMTimebase
    private var video: LoopingVideo?
    /// How far ahead pictures are handed over. A change of quality takes this long to be seen.
    private static let lead = CMTime(value: 1, timescale: 1)
    private var supply: Task<Void, Never>?
    /// The name of the still picture that was handed over last. Nil while a video is open.
    private var visibleStill: String?
    /// The latest wish that was followed.
    private var scene: Scene?
    /// How often the current video has failed. It starts again at zero with the next lock, because the reason can
    /// be over by then.
    private var failures = 0
    /// After that, the still picture stays.
    private static let mostFailures = 3
    private(set) var picturesHandedOver = 0

    /// Only the latest wish counts, however quickly they come.
    private let (scenes, wish) = AsyncStream.makeStream(of: Scene.self, bufferingPolicy: .bufferingNewest(1))

    init(renderer: AVSampleBufferVideoRenderer, clock: CMTimebase) {
        queue = DispatchSerialQueue(label: "LockScreenPlayer")
        unownedExecutor = queue.asUnownedSerialExecutor()
        self.renderer = renderer
        self.clock = clock
    }

    nonisolated func show(_ scene: Scene) { wish.yield(scene) }

    /// Ends `run()`.
    nonisolated func finish() { wish.finish() }

    /// Follows the wishes one after the other. Two changes at the same time would confuse the layer.
    func run() async {
        for await scene in scenes { await change(to: scene) }
        await closeVideo()
    }

    /// Whether the clock runs, so that the picture changes.
    var isRunning: Bool { clock.rate > 0 }

    private func change(to scene: Scene) async {
        if scene.playback == .paused || scene.video != self.scene?.video { failures = 0 }
        self.scene = scene
        if video?.file != scene.video { await closeVideo() }
        if video == nil, let file = scene.video, scene.playback > .paused, failures < Self.mostFailures {
            // The still picture stays visible while the video opens.
            showStill(scene.still)
            do {
                try await openVideo(file, showsFewerFrames: scene.playback == .reduced)
            } catch {
                Logger.lockScreen.error("The video can't be played: \(error)")
                failures += 1
                await closeVideo()
            }
        }
        if video == nil { showStill(scene.still) }
        video?.showsFewerFrames = scene.playback == .reduced
        let runs = video != nil && scene.playback > .paused
        try? clock.setRate(runs ? 1 : 0)
        supply?.cancel()
        supply = runs ? Task { while !Task.isCancelled, handOver() { try? await Task.sleep(for: .milliseconds(200)) } } : nil
    }

    private func showStill(_ picture: LockScreenPicture) {
        guard visibleStill != picture.name, let sample = picture.sample() else { return }
        renderer.enqueue(sample)
        visibleStill = picture.name
    }

    private func openVideo(_ file: URL, showsFewerFrames: Bool) async throws {
        let video = try await LoopingVideo(file)
        video.showsFewerFrames = showsFewerFrames
        try clock.setRate(0)
        try clock.setTime(.zero)
        self.video = video
        visibleStill = nil
        guard handOver() else { throw LoopingVideo.Problem.unreadable }
        // Started at once, the first pictures would not be decoded in time and be left out. The layer has a signal
        // for this moment, but it doesn't come while the clock stands still.
        try await Task.sleep(for: .milliseconds(80))
    }

    /// Hands over the pictures of the next second, as far as the layer takes them.
    ///
    /// - Returns: False when the video can't go on.
    private func handOver() -> Bool {
        guard let video else { return false }
        do {
            guard renderer.status != .failed else { throw renderer.error ?? LoopingVideo.Problem.unreadable }
            // macOS can freeze the extension. Afterwards the clock would be far ahead, and everything in between
            // would be decoded for nothing.
            if clock.time - video.position > Self.lead { try clock.setTime(video.position) }
            while renderer.isReadyForMoreMediaData, video.position < clock.time + Self.lead {
                renderer.enqueue(try video.next())
                picturesHandedOver += 1
            }
            video.prepareNextPass()
            return true
        } catch {
            Logger.lockScreen.error("The video stopped: \(error)")
            failures += 1
            self.video = nil
            // Opens it once more, or brings the still picture back.
            if let scene { wish.yield(scene) }
            return false
        }
    }

    private func closeVideo() async {
        supply?.cancel()
        guard video != nil || visibleStill == nil else { return }
        video?.close()
        video = nil
        try? clock.setRate(0)
        // The last picture stays visible until the next one is there.
        await renderer.flush(removingDisplayedImage: false)
    }
}
