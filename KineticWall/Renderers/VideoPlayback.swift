import AVFoundation

/// Plays one video in a loop for all displays that show it, so that it is decoded only once.
final class VideoPlayback {
    let url: URL
    let player = AVQueuePlayer()
    private(set) var looper: AVPlayerLooper?
    /// True once the last display has left. The playback can't be used again.
    private(set) var isOver = false

    private var loop: VideoFile.Loop?
    private var loading: Task<Void, any Error>?
    /// Whether the player leaves out frames now.
    private var showsFewerFrames = false
    /// Counts changes of quality, so that only the latest one starts the player again.
    private var qualityChanges = 0
    private var isChangingQuality = false
    /// What each display asks for.
    private var requests: [ObjectIdentifier: Playback] = [:]

    init(url: URL) {
        self.url = url
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
    }

    /// Opens the video. Displays that join later share the result.
    func load() async throws {
        let loading = loading ?? Task {
            let loop = try await VideoFile.loop(of: url)
            try Task.checkCancellation()
            self.loop = loop
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: loop.picture))
            update()
        }
        self.loading = loading
        try await loading.value
    }

    func setPlayback(_ playback: Playback, for display: AnyObject) {
        requests[ObjectIdentifier(display)] = playback
        update()
    }

    /// Ends the playback when no other display uses it.
    func leave(_ display: AnyObject) {
        requests[ObjectIdentifier(display)] = nil
        guard requests.isEmpty else { return update() }
        isOver = true
        loading?.cancel()
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }

    /// The display that asks for the most decides, because all of them show the same player.
    private var playback: Playback { requests.values.max() ?? .paused }

    private func update() {
        guard let looper, let loop else { return }
        guard playback > .paused else { return player.pause() }

        let wantsFewerFrames = playback == .reduced && loop.fewerFrames != nil
        guard wantsFewerFrames != showsFewerFrames else {
            // While the quality changes, the player starts again by itself.
            if !isChangingQuality { player.play() }
            return
        }
        showsFewerFrames = wantsFewerFrames

        // Changed during playback, a wrong frame can flash up. Stopping at the same spot for
        // a moment prevents that and is too short to notice.
        player.pause()
        for item in looper.loopingPlayerItems {
            item.videoComposition = wantsFewerFrames ? loop.fewerFrames : nil
        }
        qualityChanges += 1
        isChangingQuality = true
        let change = qualityChanges
        // Before the first frame there is no position yet, and seeking to an invalid one would crash.
        let position = player.currentTime().isNumeric ? player.currentTime() : .zero
        player.seek(to: position, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.qualityDidChange(change) }
        }
    }

    private func qualityDidChange(_ change: Int) {
        // A later change has its own seek, which is still running.
        guard change == qualityChanges else { return }
        isChangingQuality = false
        update()
    }
}
