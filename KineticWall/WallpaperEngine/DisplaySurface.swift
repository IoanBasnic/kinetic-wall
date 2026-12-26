import AppKit

/// The wallpaper on one display: a window and the renderers drawing in it.
final class DisplaySurface {
    private struct Wallpaper {
        let file: URL
        let renderer: any WallpaperRenderer
    }

    let window: WallpaperWindow
    private(set) var playback = Playback.paused
    private var current: Wallpaper?
    /// The next wallpaper while it loads. The current one stays visible until this one can be drawn.
    private var incoming: Wallpaper?
    private var loading: Task<Void, Never>?
    /// The wallpaper before, while the current one fades in over it. Both play, so it must not take long.
    private var outgoing: Wallpaper?
    private let fadeDuration: TimeInterval

    init(frame: CGRect, fadeDuration: TimeInterval) {
        window = WallpaperWindow(frame: frame)
        self.fadeDuration = fadeDuration
    }

    /// Where the window really is. macOS can move windows when displays change.
    var frame: CGRect { window.frame }

    /// The file that is visible, or will be as soon as it has loaded.
    var file: URL? { (incoming ?? current)?.file }

    func show(_ file: URL, with renderer: any WallpaperRenderer, onFailure: @escaping (any Error) -> Void) {
        discardIncoming()
        incoming = Wallpaper(file: file, renderer: renderer)
        // Its first frame would appear at once otherwise, before the fade begins.
        renderer.view.alphaValue = current == nil ? 1 : 0
        attach(renderer.view)
        renderer.setPlayback(playback)

        loading = Task { [weak self] in
            do {
                try await renderer.prepare()
                self?.incomingIsReady(renderer)
            } catch {
                guard let self, incoming?.renderer === renderer else { return }
                discardIncoming()
                onFailure(error)
            }
        }
    }

    func setPlayback(_ playback: Playback) {
        guard playback != self.playback else { return }
        self.playback = playback
        for wallpaper in [outgoing, current, incoming] { wallpaper?.renderer.setPlayback(playback) }
    }

    func move(to frame: CGRect) {
        window.setFrame(frame, display: true)
    }

    func close() {
        discardIncoming()
        finishFade()
        discard(current)
        current = nil
        window.close()
    }

    private func attach(_ view: NSView) {
        guard let content = window.contentView else { return }
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        content.addSubview(view)
    }

    private func incomingIsReady(_ renderer: any WallpaperRenderer) {
        // Another wallpaper may have been chosen while this one loaded.
        guard let incoming, incoming.renderer === renderer else { return }
        // Never more than two at a time, however fast the user moves on.
        finishFade()
        outgoing = current
        current = incoming
        self.incoming = nil
        loading = nil
        // Until now there was nothing to show, and the system wallpaper stayed visible.
        window.orderFrontRegardless()
        // A wallpaper that is paused or can't be seen changes without a fade.
        if outgoing != nil, playback > .paused, fadeDuration > 0 { fadeIn(incoming) } else { finishFade() }
    }

    private func fadeIn(_ wallpaper: Wallpaper) {
        Task { [weak self, fadeDuration] in
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = fadeDuration
                wallpaper.renderer.view.animator().alphaValue = 1
            }
            // Another change may have ended this fade early.
            if self?.current?.renderer === wallpaper.renderer { self?.finishFade() }
        }
    }

    private func finishFade() {
        discard(outgoing)
        outgoing = nil
        current?.renderer.view.alphaValue = 1
    }

    private func discardIncoming() {
        loading?.cancel()
        loading = nil
        discard(incoming)
        incoming = nil
    }

    private func discard(_ wallpaper: Wallpaper?) {
        wallpaper?.renderer.tearDown()
        wallpaper?.renderer.view.removeFromSuperview()
    }
}
