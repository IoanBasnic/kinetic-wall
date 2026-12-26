import AppKit
import IOSurface
import Metal
import QuartzCore

/// Draws a scene on one display, again and again, and tells it where the pointer is.
final class SceneRenderer: NSObject, WallpaperRenderer {
    var view: NSView { sceneView }

    private let scene: Result<WallpaperScene, any Error>
    private let sceneView = SceneView()
    /// Asked before each frame. macOS tells every app where the pointer is, without a permission, while
    /// watching its events would need one. Clicks are none of the scene's business.
    private let pointerLocation: () -> CGPoint

    private var prepared: SceneGraphics.Prepared?
    private var link: CAMetalDisplayLink?
    private var playback = Playback.paused
    private var pointer = ScenePointer()
    private var time = WallpaperScene.startTime
    /// When the last frame was to appear. Nil after a pause.
    private var lastFrame: Double?
    private var stillPicture: Task<Void, Never>?

    /// - Parameter scene: A failure is reported by `prepare()`.
    init(
        scene: Result<WallpaperScene, any Error>, pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation }
    ) {
        self.scene = scene
        self.pointerLocation = pointerLocation
        super.init()
        sceneView.sizeDidChange = { [weak self] in self?.sizeDidChange() }
    }

    func prepare() async throws {
        guard let graphics = SceneGraphics.shared else { throw SceneGraphics.Problem.unavailable }
        let scene = try scene.get()
        prepared = try await graphics.prepare(scene)
        try Task.checkCancellation()

        sceneView.metalLayer.device = graphics.device
        sceneView.scene = scene
        try await showStillPicture()
        try Task.checkCancellation()

        let link = CAMetalDisplayLink(metalLayer: sceneView.metalLayer)
        link.delegate = self
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
        update()
    }

    func setPlayback(_ playback: Playback) {
        self.playback = playback
        update()
    }

    func tearDown() {
        stillPicture?.cancel()
        link?.invalidate()
        (link, prepared) = (nil, nil)
    }

    /// Starts and stops drawing.
    private func update() {
        guard let link, case .success(let scene) = scene else { return }
        guard playback > .paused else {
            link.isPaused = true
            lastFrame = nil
            return
        }
        let rate = Float(scene.framesPerSecond(playback))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.isPaused = false
    }

    // MARK: - Standing still

    /// Shows the current moment as a still picture on top of everything else.
    ///
    /// The graphics chip can only show frames while the window is visible. Without this picture, a wallpaper
    /// would appear black at first.
    private func showStillPicture() async throws {
        while let graphics = SceneGraphics.shared, !Task.isCancelled {
            // A view that isn't in its place yet has no size, and gets its picture as soon as it has one.
            let size = sceneView.metalLayer.drawableSize
            guard size.width >= 1, size.height >= 1 else { return }
            let picture = try await graphics.surface(of: scene.get(), at: moment(size: size))
            // Meanwhile it may have begun to move, or got another size.
            guard link == nil || playback == .paused else { return }
            guard size != sceneView.metalLayer.drawableSize else { return sceneView.stillPicture = picture }
        }
    }

    private func sizeDidChange() {
        // While the scene moves, the next frame has the new size anyway.
        guard link != nil, playback == .paused else { return }
        stillPicture?.cancel()
        stillPicture = Task { try? await showStillPicture() }
    }

    // MARK: - Moving

    /// Where the pointer is on this display, in the units of the scene.
    private var pointerOnDisplay: SIMD2<Double>? {
        guard let window = sceneView.window, sceneView.bounds.height > 0 else { return nil }
        let place = sceneView.convert(window.convertPoint(fromScreen: pointerLocation()), from: nil)
        guard sceneView.bounds.contains(place) else { return nil }
        return SIMD2(place.x, sceneView.bounds.height - place.y) / sceneView.bounds.height
    }

    private func moment(size: CGSize) -> SceneMoment {
        SceneMoment(
            size: SIMD2(Float(size.width), Float(size.height)), pointer: SIMD2(pointer.position),
            velocity: SIMD2(pointer.velocity), presence: Float(pointer.presence), time: Float(time)
        )
    }
}

extension SceneRenderer: CAMetalDisplayLinkDelegate {
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        guard let prepared, playback > .paused else { return }
        // If the app was busy for a moment, the scene goes on slowly instead of jumping ahead.
        let passed = lastFrame.map { min(max(update.targetPresentationTimestamp - $0, 0), 0.1) } ?? 0
        lastFrame = update.targetPresentationTimestamp
        time = (time + passed).truncatingRemainder(dividingBy: WallpaperScene.loop)
        pointer.update(pointerOnDisplay, after: passed)

        let drawable = update.drawable, picture = drawable.texture
        if sceneView.stillPicture != nil {
            drawable.addPresentedHandler { [weak self] drawable in
                // 0 means that it never reached the screen.
                guard drawable.presentedTime > 0 else { return }
                Task { @MainActor in self?.sceneView.stillPicture = nil }
            }
        }
        let moment = moment(size: CGSize(width: picture.width, height: picture.height))
        SceneGraphics.shared?.draw(prepared, at: moment, into: picture) { $0.present(drawable) }
    }
}

/// A view that the graphics chip draws into directly.
private final class SceneView: NSView {
    let metalLayer = CAMetalLayer()
    private let stillLayer = CALayer()
    var sizeDidChange: () -> Void = {}

    /// Decides how many pixels the picture needs.
    var scene: WallpaperScene? {
        didSet { updateSize() }
    }

    /// Covers what the graphics chip has drawn.
    var stillPicture: IOSurface? {
        didSet {
            withoutAnimation {
                stillLayer.contents = stillPicture
                stillLayer.isHidden = stillPicture == nil
            }
        }
    }

    init() {
        super.init(frame: .zero)
        metalLayer.pixelFormat = SceneGraphics.pixelFormat
        metalLayer.colorspace = SceneGraphics.colorSpace
        // Two are enough while there is time for each frame, and each one takes up memory.
        metalLayer.maximumDrawableCount = 2
        stillLayer.isHidden = true
        layerContentsRedrawPolicy = .never
        wantsLayer = true
        layer?.addSublayer(metalLayer)
        layer?.addSublayer(stillLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("SceneView is only created in code") }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        withoutAnimation {
            metalLayer.frame = bounds
            stillLayer.frame = bounds
        }
        updateSize()
    }

    private func updateSize() {
        guard let scene, bounds.height > 0 else { return }
        // The layer stretches the picture to its own size.
        let scale = scene.pixelsPerPoint(height: bounds.height)
        let size = CGSize(width: max((bounds.width * scale).rounded(), 1), height: max((bounds.height * scale).rounded(), 1))
        guard size != metalLayer.drawableSize else { return }
        metalLayer.drawableSize = size
        sizeDidChange()
    }

    /// Layers glide to a new place or picture otherwise.
    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
