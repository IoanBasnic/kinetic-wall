import AppKit
import Observation
import OSLog

/// Shows the wallpaper on every display. The only part of the app that controls what plays there.
@Observable
final class WallpaperEngine {
    /// The connected displays. Empty until the engine has something to do for the first time.
    private(set) var displays: [Display] = []
    /// Whether the user paused the wallpaper. Remembered between launches.
    private(set) var isPaused: Bool {
        didSet { defaults.set(isPaused, forKey: Self.isPausedKey) }
    }
    /// Why the last wallpaper could not be shown, in words for the user.
    private(set) var problem: String?

    /// What to do while the Mac runs on its battery. Remembered between launches.
    var batteryBehavior: BatteryBehavior {
        didSet {
            defaults.set(batteryBehavior.rawValue, forKey: Self.batteryBehaviorKey)
            updatePlayback()
            didChange()
        }
    }

    /// Plays although “Reduce motion” is on for the whole Mac. Remembered between launches.
    var playsDespiteReducedMotion: Bool {
        didSet {
            defaults.set(playsDespiteReducedMotion, forKey: Self.playsDespiteReducedMotionKey)
            updatePlayback()
            didChange()
        }
    }

    /// Whether “Reduce motion” is on for the whole Mac.
    var reducesMotion: Bool { system.reducesMotion }

    /// Whether nothing should move by itself, not even in the app's own window.
    var avoidsMotion: Bool { system.reducesMotion && !playsDespiteReducedMotion }

    /// Whether any connected display has a wallpaper.
    var hasWallpaper: Bool { displays.contains { files[$0.id] != nil } }

    /// Set while the wallpaper is held back, for example to save power.
    var playbackLimit: PlaybackLimit? {
        PlaybackPolicy.limit(system: systemForPlayback, onBattery: batteryBehavior)
    }

    /// Whether wallpapers should stay as they are: the user paused them, or nobody can see the desktop.
    var isResting: Bool { isPaused || !system.showsDesktop }

    /// Called when displays, the state of the Mac, a pause by the user or a setting have changed.
    @ObservationIgnored var didChange: () -> Void = {}

    private var files = PerDisplay<URL>()
    private var system = SystemState()
    /// The state of the Mac, with the exception that the user made for wallpapers.
    private var systemForPlayback: SystemState {
        var system = system
        system.reducesMotion = avoidsMotion
        return system
    }

    @ObservationIgnored private var surfaces: [DisplayID: DisplaySurface] = [:]
    @ObservationIgnored private var covered: Set<DisplayID> = []
    @ObservationIgnored private var coverageMonitor: CoverageMonitor?

    @ObservationIgnored private let connectedDisplays: @MainActor () -> [Display]
    @ObservationIgnored private let coveredDisplays: @MainActor ([Display], [DisplayID: NSWindow]) -> Set<DisplayID>
    @ObservationIgnored private let makeRenderer: @MainActor (URL) -> any WallpaperRenderer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fadeDuration: TimeInterval

    private static let batteryBehaviorKey = "batteryBehavior"
    private static let isPausedKey = "isPaused"
    private static let playsDespiteReducedMotionKey = "playsDespiteReducedMotion"

    /// The parameters exist for tests. The app uses the defaults.
    ///
    /// - Parameter fadeDuration: How long wallpapers take to fade into each other, in seconds.
    init(
        connectedDisplays: @escaping @MainActor () -> [Display] = Display.connected,
        coveredDisplays: @escaping @MainActor ([Display], [DisplayID: NSWindow]) -> Set<DisplayID>
            = Coverage().coveredDisplays,
        makeRenderer: @escaping @MainActor (URL) -> any WallpaperRenderer = WallpaperRenderers().renderer,
        defaults: UserDefaults = .standard, fadeDuration: TimeInterval = 1
    ) {
        self.connectedDisplays = connectedDisplays
        self.coveredDisplays = coveredDisplays
        self.makeRenderer = makeRenderer
        self.defaults = defaults
        self.fadeDuration = fadeDuration
        batteryBehavior = defaults.string(forKey: Self.batteryBehaviorKey)
            .flatMap(BatteryBehavior.init) ?? .reduceQuality
        isPaused = defaults.bool(forKey: Self.isPausedKey)
        playsDespiteReducedMotion = defaults.bool(forKey: Self.playsDespiteReducedMotionKey)
        coverageMonitor = CoverageMonitor { [weak self] in self?.checkCoverage() }
    }

    /// Changes what the displays show. A display whose file stays the same is not disturbed.
    func show(_ files: PerDisplay<URL>) {
        self.files = files
        problem = nil
        matchDisplays()
        for (id, surface) in surfaces {
            if let file = files[id], file != surface.file { show(file, on: surface) }
        }
        updatePlayback()
    }

    func togglePause() {
        isPaused.toggle()
        updatePlayback()
        didChange()
    }

    func dismissProblem() {
        problem = nil
    }

    // MARK: - Reacting to the Mac

    func displaysDidChange() {
        matchDisplays()
        updatePlayback()
        didChange()
    }

    func systemDidChange(to state: SystemState) {
        guard state != system else { return }
        system = state
        updatePlayback()
        didChange()
    }

    private func checkCoverage() {
        let nowCovered = coveredDisplays(connectedDisplays(), surfaces.mapValues(\.window))
        guard nowCovered != covered else { return }
        covered = nowCovered
        updatePlayback()
    }

    // MARK: - Playback

    private func playback(isCovered: Bool) -> Playback {
        PlaybackPolicy.playback(
            isPausedByUser: isPaused, isCovered: isCovered, system: systemForPlayback, onBattery: batteryBehavior
        )
    }

    private func updatePlayback() {
        // What covers the wallpaper matters only while it would play otherwise.
        let couldPlay = !surfaces.isEmpty && playback(isCovered: false) > .paused
        if couldPlay, coverageMonitor?.isRunning == false {
            covered = coveredDisplays(connectedDisplays(), surfaces.mapValues(\.window))
        }
        coverageMonitor?.isRunning = couldPlay

        for (id, surface) in surfaces {
            let playback = playback(isCovered: covered.contains(id))
            guard playback != surface.playback else { continue }
            surface.setPlayback(playback)
            Logger.engine.notice("""
                Playback \(String(describing: playback), privacy: .public) \
                on display \(id.rawValue, privacy: .private(mask: .hash)): \
                paused by user \(self.isPaused), covered \(self.covered.contains(id)), \
                \(String(describing: self.system), privacy: .public), \
                battery setting \(self.batteryBehavior.rawValue, privacy: .public)
                """)
        }
    }

    // MARK: - Displays

    /// Gives every display with a wallpaper one window in the right place and closes all others.
    private func matchDisplays() {
        let connected = connectedDisplays()
        if connected != displays { displays = connected }
        // Displays without a wallpaper get no window, and the system wallpaper stays visible.
        let changes = DisplayChanges(
            windows: surfaces.mapValues(\.frame), connected: connected.filter { files[$0.id] != nil }
        )
        guard !changes.isEmpty else { return }

        for id in changes.removed {
            surfaces.removeValue(forKey: id)?.close()
        }
        for display in changes.reframed {
            surfaces[display.id]?.move(to: display.frame)
        }
        for display in changes.added {
            let surface = DisplaySurface(frame: display.frame, fadeDuration: fadeDuration)
            surfaces[display.id] = surface
            if let file = files[display.id] { show(file, on: surface) }
        }
        Logger.engine.info("""
            Displays: \(changes.added.count) added, \(changes.removed.count) removed, \
            \(changes.reframed.count) moved or resized, \(self.surfaces.count) in use
            """)
    }

    private func show(_ file: URL, on surface: DisplaySurface) {
        surface.show(file, with: makeRenderer(file)) { [weak self] error in
            Logger.engine.error("Can't show \(file.lastPathComponent, privacy: .private): \(error)")
            self?.problem = error.localizedDescription
        }
    }
}
