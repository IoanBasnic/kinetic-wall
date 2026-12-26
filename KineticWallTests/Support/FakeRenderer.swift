import AppKit
@testable import KineticWall

/// A renderer that draws nothing and lets the test decide when it has loaded.
@MainActor
final class FakeRenderer: WallpaperRenderer {
    let video: URL
    let view = NSView()
    private(set) var playback = Playback.paused
    private(set) var isTornDown = false
    private let (outcomes, outcome) = AsyncStream.makeStream(of: Result<Void, any Error>.self)

    init(video: URL) { self.video = video }

    func finishLoading() { outcome.yield(.success(())) }
    func failLoading(_ error: any Error) { outcome.yield(.failure(error)) }

    func prepare() async throws {
        for await outcome in outcomes { return try outcome.get() }
        throw CancellationError()
    }

    func setPlayback(_ playback: Playback) { self.playback = playback }
    func tearDown() { isTornDown = true }
}

/// An engine with pretend displays and renderers. Its windows are real, but tiny.
@MainActor
final class PretendDesk {
    var displays: [Display]
    /// The displays whose wallpaper is hidden behind windows. Checked about once a second, as in the app.
    var covered: Set<DisplayID> = []
    var rendererLoadsAtOnce = true
    private(set) var renderers: [FakeRenderer] = []
    private(set) lazy var engine = WallpaperEngine(
        connectedDisplays: { [unowned self] in displays },
        coveredDisplays: { [unowned self] _, _ in covered },
        makeRenderer: { [unowned self] video in
            let renderer = FakeRenderer(video: video)
            if rendererLoadsAtOnce { renderer.finishLoading() }
            renderers.append(renderer)
            return renderer
        },
        defaults: defaults, fadeDuration: fadeDuration
    )
    private let defaults: UserDefaults
    private let fadeDuration: TimeInterval

    init(displays: [Display], defaults: UserDefaults = TemporaryDefaults(), fadeDuration: TimeInterval = 0) {
        self.displays = displays
        self.defaults = defaults
        self.fadeDuration = fadeDuration
    }

    /// The renderers that have not been torn down.
    var activeRenderers: [FakeRenderer] { renderers.filter { !$0.isTornDown } }

    /// What each of those has been told to do.
    var playbacks: [Playback] { activeRenderers.map(\.playback) }

    /// Whether there is exactly one open wallpaper window per display, in the right place.
    var windowsMatchDisplays: Bool { windowsMatch(displays) }

    func windowsMatch(_ displays: [Display]) -> Bool {
        OnScreen.wallpaperWindows.map(\.frame).sorted(by: Self.order)
            == displays.map(\.frame).sorted(by: Self.order)
    }

    private static func order(_ a: CGRect, _ b: CGRect) -> Bool {
        (a.minX, a.minY, a.width, a.height) < (b.minX, b.minY, b.width, b.height)
    }
}

extension Display {
    /// A pretend display in slot 0, 1, 2… from left to right.
    static func pretend(_ name: String, slot: Int, size: CGSize = CGSize(width: 32, height: 20)) -> Display {
        let frame = CGRect(origin: CGPoint(x: slot * 40, y: 0), size: size)
        return Display(id: DisplayID(rawValue: name), name: "Display \(name)", frame: frame, usableFrame: frame)
    }
}

extension WallpaperEngine {
    /// Shows one video on all displays, or none.
    func show(_ video: URL?) { show(PerDisplay(shared: video)) }
}
