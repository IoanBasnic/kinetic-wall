import SwiftUI

/// Shows a moving wallpaper inside the app's own window. Transparent until the first frame is there, and
/// still while the window can't be seen or the user wants less motion.
struct WallpaperPreview: View {
    @Environment(WallpaperEngine.self) private var engine
    private let id: String
    private let makeRenderer: () -> any WallpaperRenderer

    /// - Parameter file: The file of a wallpaper in the library.
    init(file: URL) {
        id = file.path
        makeRenderer = { WallpaperRenderers().renderer(for: file) }
    }

    /// Shows a scene that may not be in the library.
    init(scene: WallpaperScene) {
        id = scene.rawValue
        makeRenderer = { SceneRenderer(scene: .success(scene)) }
    }

    var body: some View {
        PreviewContainer(makeRenderer: makeRenderer, isStill: engine.avoidsMotion)
            .id(id)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct PreviewContainer: NSViewRepresentable {
    let makeRenderer: () -> any WallpaperRenderer
    let isStill: Bool

    func makeNSView(context: Context) -> PreviewView { PreviewView(renderer: makeRenderer()) }
    func updateNSView(_ view: PreviewView, context: Context) { view.isStill = isStill }
    static func dismantleNSView(_ view: PreviewView, coordinator: ()) { view.stop() }
}

/// Holds a renderer of its own, because the wallpaper engine controls only what is on the desktop.
final class PreviewView: NSView {
    var isStill = false {
        didSet { if isStill != oldValue { updatePlayback() } }
    }
    private let renderer: any WallpaperRenderer
    private var loading: Task<Void, Never>?
    private var visibility: NotificationObserver?

    init(renderer: any WallpaperRenderer) {
        self.renderer = renderer
        super.init(frame: .zero)
        renderer.view.autoresizingMask = [.width, .height]
        addSubview(renderer.view)
        // If the wallpaper can't be shown, the still picture below stays visible.
        loading = Task { [renderer] in try? await renderer.prepare() }
        visibility = NotificationObserver(NSWindow.didChangeOcclusionStateNotification, in: .default) { [weak self] in
            self?.updatePlayback()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("PreviewView is only created in code") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePlayback()
    }

    func stop() {
        visibility = nil
        loading?.cancel()
        renderer.tearDown()
    }

    private func updatePlayback() {
        renderer.setPlayback(!isStill && window?.occlusionState.contains(.visible) == true ? .full : .paused)
    }
}
