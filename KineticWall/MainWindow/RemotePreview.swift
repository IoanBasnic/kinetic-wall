import AVFoundation
import SwiftUI

/// Plays a video from the internet without sound, again and again. Transparent until the first picture is there, and
/// still while the window can't be seen or the user wants less motion.
struct RemotePreview: View {
    let url: URL
    @Environment(WallpaperEngine.self) private var engine

    var body: some View {
        RemotePlayerContainer(url: url, isStill: engine.avoidsMotion)
            .id(url)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct RemotePlayerContainer: NSViewRepresentable {
    let url: URL
    let isStill: Bool

    func makeNSView(context: Context) -> RemotePlayerView { RemotePlayerView(url: url) }
    func updateNSView(_ view: RemotePlayerView, context: Context) { view.isStill = isStill }
    static func dismantleNSView(_ view: RemotePlayerView, coordinator: ()) { view.stop() }
}

/// Simpler than the renderer of the wallpaper: a short pause between two rounds is no problem here.
final class RemotePlayerView: NSView {
    var isStill = false {
        didSet { if isStill != oldValue { updatePlayback() } }
    }
    let player: AVPlayer
    /// Set when the sound is switched off. Nothing plays before.
    private(set) var isReady = false
    private var status: NSKeyValueObservation?
    private var visibility: NotificationObserver?
    private var end: NotificationObserver?

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .none
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        super.init(frame: .zero)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        self.layer = layer
        wantsLayer = true
        visibility = NotificationObserver(NSWindow.didChangeOcclusionStateNotification, in: .default) { [weak self] in
            self?.updatePlayback()
        }
        end = NotificationObserver(AVPlayerItem.didPlayToEndTimeNotification, in: .default, from: item) { [player] in
            player.seek(to: .zero)
        }
        // Only then does the player know the tracks. macOS doesn't say on which thread it reports that.
        status = item.observe(\.status, options: .initial) { [weak self] item, _ in
            if item.status == .readyToPlay { Task { @MainActor in self?.begin() } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemotePlayerView is only created in code") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePlayback()
    }

    func stop() {
        visibility = nil
        end = nil
        status = nil
        isReady = false
        player.pause()
        // Stops loading as well.
        player.replaceCurrentItem(with: nil)
    }

    private func begin() {
        guard !isReady, let item = player.currentItem else { return }
        // Muting is not enough. A muted sound track would still keep the Mac from going to sleep.
        for track in item.tracks where track.assetTrack?.mediaType == .audio { track.isEnabled = false }
        isReady = true
        updatePlayback()
    }

    private func updatePlayback() {
        if isReady, !isStill, window?.occlusionState.contains(.visible) == true { player.play() } else { player.pause() }
    }
}
