import Foundation
import Observation
import OSLog

/// Remembers what the user chose for each display and for the Lock Screen, moves playlists on, and lets the engine show
/// the result.
@Observable
final class Desktop {
    @ObservationIgnored let library: Library
    @ObservationIgnored let engine: WallpaperEngine
    /// Called with the files for the Lock Screen of each display, whenever something may have changed.
    @ObservationIgnored var didUpdate: (PerDisplay<URL>) -> Void = { _ in }
    @ObservationIgnored private let player: PlaylistPlayer
    @ObservationIgnored private let defaults: UserDefaults
    private var choice: PerDisplay<DesktopChoice>
    /// The wallpaper that only the Lock Screen shows, on all displays. Nil if it shows the same as the desktop.
    private(set) var lockScreenWallpaper: UUID?
    /// What the engine was told last.
    @ObservationIgnored private var shown = PerDisplay<URL>()

    private static let choiceKey = "wallpapers"
    private static let lockScreenKey = "lockScreenWallpaper"

    init(
        library: Library, engine: WallpaperEngine, defaults: UserDefaults = .standard, player: PlaylistPlayer? = nil
    ) {
        self.library = library
        self.engine = engine
        self.defaults = defaults
        self.player = player ?? PlaylistPlayer(defaults: defaults)
        choice = defaults.string(forKey: Self.choiceKey).flatMap {
            try? JSONDecoder().decode(PerDisplay<DesktopChoice>.self, from: Data($0.utf8))
        } ?? PerDisplay()
        lockScreenWallpaper = defaults.string(forKey: Self.lockScreenKey).flatMap(UUID.init)

        library.didDelete = { [weak self] id in self?.forget(id) }
        library.didChange = { [weak self] in self?.update() }
        engine.didChange = { [weak self] in self?.update() }
        self.player.mayBeDue = { [weak self] in self?.update() }
    }

    /// Shows the same as when the app last ran.
    func restore() {
        // The engine finds the displays and reports them. Without displays, no playlist would be due.
        engine.displaysDidChange()
    }

    // MARK: - What is where

    /// The connected displays that show a wallpaper now, chosen by itself or as part of a playlist.
    func displays(showing wallpaper: Wallpaper) -> [Display] {
        let id = wallpaper.id
        return engine.displays.filter { choice[$0.id].flatMap(self.wallpaper) == id }
    }

    /// What a display shows now, chosen by itself or as part of a playlist.
    func wallpaper(on display: Display) -> Wallpaper? { choice[display.id].flatMap(self.wallpaper).flatMap(library.wallpaper(_:)) }

    /// The playlist that the user has given a display.
    func playlist(on display: Display) -> Playlist? {
        if case .playlist(let id) = choice[display.id] { library.playlist(id) } else { nil }
    }

    /// The connected displays that the user has given this wallpaper or playlist.
    func displays(with item: DesktopChoice) -> [Display] {
        engine.displays.filter { choice[$0.id] == item }
    }

    /// Where a playlist is, if it has been on the desktop.
    func position(of playlist: Playlist) -> PlaylistPosition? { player.positions[playlist.id] }

    /// When the next wallpaper of a playlist appears. Nil while nothing changes by itself.
    func nextChange(of playlist: Playlist) -> Date? { player.nextChanges[playlist.id] }

    // MARK: - Changing it

    /// Shows a wallpaper or playlist on all connected displays.
    func set(_ item: DesktopChoice) {
        change { $0.set(item, onAll: connected) }
    }

    /// Shows a wallpaper or playlist on one display. The others keep theirs.
    func set(_ item: DesktopChoice, on display: Display) {
        change { $0.set(item, on: display.id, among: connected) }
    }

    // MARK: - Lock Screen

    /// Gives the Lock Screen a wallpaper of its own.
    ///
    /// - Parameter wallpaper: Nil for the same as on the desktop from now on, also when that changes.
    func setLockScreen(_ wallpaper: Wallpaper?) {
        lockScreenWallpaper = wallpaper?.id
        defaults.set(lockScreenWallpaper?.uuidString, forKey: Self.lockScreenKey)
        update()
    }

    /// Lets the Lock Screen keep what it shows now, although the desktop is about to change.
    func keepLockScreen() {
        if lockScreenWallpaper == nil, let current = engine.displays.first.flatMap(wallpaper(on:)) { setLockScreen(current) }
    }

    /// What the Lock Screen shows on a display.
    func lockScreenWallpaper(on display: Display) -> Wallpaper? {
        lockScreenWallpaper.flatMap(library.wallpaper(_:)) ?? wallpaper(on: display)
    }

    var canShowNext: Bool {
        connected.contains { display in
            switch choice[display] {
            case .wallpaper: library.count > 1
            case .playlist(let id): (player.positions[id]?.count ?? 0) > 1
            case nil: false
            }
        }
    }

    /// Every connected display moves on: in its playlist, or else to the wallpaper that follows in the library.
    func showNext() {
        player.skip(plans)
        change {
            $0.update(connected) { item in
                guard case .wallpaper(let id) = item else { return item }
                return library.wallpaper(after: id)?.choice ?? item
            }
        }
    }

    private func forget(_ id: UUID) {
        // The wallpaper of a deleted playlist stays. The desktop should not suddenly be empty.
        let replacement = player.forget(id).map { DesktopChoice.wallpaper($0.wallpaper) }
        if lockScreenWallpaper == id {
            lockScreenWallpaper = nil
            defaults.set(nil as String?, forKey: Self.lockScreenKey)
        }
        change { $0 = $0.compactMap { $0.id == id ? replacement : $0 } }
    }

    private func change(_ change: (inout PerDisplay<DesktopChoice>) -> Void) {
        change(&choice)
        do {
            defaults.set(String(decoding: try JSONEncoder().encode(choice), as: UTF8.self), forKey: Self.choiceKey)
        } catch {
            Logger.library.error("Can't remember the wallpapers: \(error)")
        }
        update(isNewChoice: true)
    }

    // MARK: - Keeping up to date

    /// Finds out what every display should show now, and lets the engine show it. Can be called at any time.
    private func update(isNewChoice: Bool = false) {
        player.update(plans, isResting: engine.isResting)
        let files = choice.compactMap { wallpaper($0).flatMap(library.wallpaper(_:)).map(library.file) }
        didUpdate(lockScreenWallpaper.flatMap(library.wallpaper(_:)).map { PerDisplay(shared: library.file(of: $0)) } ?? files)
        // Without a new choice, a wallpaper that can't be shown is not tried again and again.
        guard isNewChoice || files != shown else { return }
        shown = files
        engine.show(files)
    }

    private var connected: [DisplayID] { engine.displays.map(\.id) }

    /// The playlists on the connected displays.
    private var plans: [UUID: PlaylistPlan] {
        connected.reduce(into: [:]) { plans, display in
            guard case .playlist(let id) = choice[display], plans[id] == nil else { return }
            plans[id] = library.playlist(id).map(library.plan)
        }
    }

    /// The wallpaper to show for a choice.
    private func wallpaper(_ item: DesktopChoice) -> UUID? {
        switch item {
        case .wallpaper(let id): id
        case .playlist(let id): player.positions[id]?.wallpaper
        }
    }
}
