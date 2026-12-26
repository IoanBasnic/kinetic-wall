import AVFoundation
import QuartzCore

/// Our wallpaper in one place on the screen.
final class LockScreenSurface {
    /// What macOS needs to show it.
    let number: UInt32
    let player: LockScreenPlayer
    private let context: NSObject
    private let root = CALayer()
    /// Shows the still picture and the video. It has to be there from the start: macOS doesn't show a video layer
    /// that is added later.
    private let layer = AVSampleBufferDisplayLayer()
    private var scene: LockScreenPlayer.Scene
    /// The video that belongs to the wallpaper, whether it is open or not.
    private var file: URL?
    private var closing: Task<Void, Never>?
    private let closingDelay: Duration

    /// Nil if this macOS works differently.
    ///
    /// - Parameter closingDelay: How long a paused video stays on its last picture. After unlocking, our own window
    ///   needs a moment to cover the system wallpaper again.
    init?(place: Place, still: LockScreenPicture, video: URL?, closingDelay: Duration) {
        guard let (context, number) = SurfaceContext.make(for: place.display),
              let clock = try? CMTimebase(sourceClock: .hostTimeClock) else { return nil }
        (self.context, self.number, file, self.closingDelay) = (context, number, video, closingDelay)
        scene = LockScreenPlayer.Scene(still: still)
        // Unlike its layer, the renderer is made to be used away from the main thread.
        nonisolated(unsafe) let renderer = layer.sampleBufferRenderer
        player = LockScreenPlayer(renderer: renderer, clock: clock)

        layer.controlTimebase = clock
        layer.videoGravity = .resizeAspectFill
        layer.preferredDynamicRange = .standard
        Self.keepOutOfItsOwnPlane(layer)
        root.contentsScale = place.scale
        root.contentsGravity = .resizeAspectFill
        root.contents = still.surface
        root.addSublayer(layer)
        resize(to: place.size ?? CGSize(width: 1920, height: 1200))

        let player = player
        Task { await player.run() }
        player.show(scene)
        context.setValue(root, forKey: "layer")
        CATransaction.flush()
    }

    func show(_ still: LockScreenPicture, video: URL?) {
        guard still != scene.still || video != file else { return }
        file = video
        scene.still = still
        scene.video = scene.playback > .paused ? video : nil
        Self.change { root.contents = still.surface }
        player.show(scene)
    }

    func setPlayback(_ playback: Playback) {
        guard playback != scene.playback else { return }
        closing?.cancel()
        scene.playback = playback
        if playback > .paused { scene.video = file }
        player.show(scene)
        guard playback == .paused, scene.video != nil else { return }
        closing = Task {
            try? await Task.sleep(for: closingDelay)
            guard !Task.isCancelled else { return }
            scene.video = nil
            player.show(scene)
        }
    }

    func resize(to size: CGSize) {
        guard root.bounds.size != size else { return }
        Self.change {
            root.frame = CGRect(origin: .zero, size: size)
            layer.frame = root.bounds
        }
    }

    func close() {
        closing?.cancel()
        player.finish()
        SurfaceContext.close(context)
    }

    /// Changes layers at once instead of animating them.
    private static func change(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
        CATransaction.flush()
    }

    /// To save power, macOS can show a video on its own, past everything else. Behind the clock and the password
    /// field that can leave a black picture. The switch for it is private, so it is used only where it exists.
    private static func keepOutOfItsOwnPlane(_ layer: AVSampleBufferDisplayLayer) {
        let name = NSSelectorFromString("_setDisallowsVideoLayerDisplayCompositing:")
        guard let method = class_getInstanceMethod(AVSampleBufferDisplayLayer.self, name) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method_getImplementation(method), to: Setter.self)(layer, name, true)
    }
}
