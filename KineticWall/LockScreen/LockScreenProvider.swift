import Foundation

/// Shows the wallpaper on the Lock Screen.
///
/// macOS has no official way to do that. Everything that depends on undocumented behavior stays behind this
/// protocol, so that it can be exchanged or removed without touching the rest of the app.
protocol LockScreenProvider {
    /// Why it can't work on this Mac, in words for the user. Nil if it can.
    var obstacle: String? { get }

    /// Whether macOS shows our wallpaper on the Lock Screen. The user decides that in System Settings.
    var isChosen: Bool { get }

    /// Calls `action` when `isChosen` may have changed, as long as the result is kept.
    func watchChoice(_ action: @escaping @MainActor () -> Void) -> AnyObject?

    /// Prepares wallpapers for the Lock Screen and shows them there from now on.
    ///
    /// - Throws: An error with a message for the user if none of them can be prepared.
    func show(_ content: LockScreenWish) async throws

    /// Removes everything that was prepared.
    func clear() throws

    /// Restarts the part of macOS that shows wallpapers. It can lose track of ours after an update of the app.
    func restartService() throws
}

/// What should be on the Lock Screen.
nonisolated struct LockScreenWish: Equatable, Sendable {
    /// The files of the wallpapers in the library.
    var wallpapers = PerDisplay<URL>()
    var isPausedByUser = false
    var onBattery = BatteryBehavior.reduceQuality
    var playsDespiteReducedMotion = false
}
