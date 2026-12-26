import Foundation
@testable import KineticWall

/// Stands in for the part of macOS that shows the Lock Screen.
@MainActor
final class FakeLockScreenProvider: LockScreenProvider {
    var obstacle: String?
    var restarts = 0
    var isChosen = false
    var problem: (any Error)?
    private(set) var shown: [LockScreenWish] = []
    private(set) var clears = 0
    private(set) var tell: @MainActor () -> Void = {}
    func watchChoice(_ action: @escaping @MainActor () -> Void) -> AnyObject? {
        tell = action
        return self
    }
    func show(_ wish: LockScreenWish) async throws {
        shown.append(wish)
        if let problem { throw problem }
    }
    func clear() { clears += 1 }
    func restartService() throws {
        restarts += 1
        if let problem { throw problem }
    }
}

extension LockScreen {
    /// One that never touches macOS.
    static func pretend(_ provider: FakeLockScreenProvider = FakeLockScreenProvider(), defaults: UserDefaults = TemporaryDefaults()) -> LockScreen {
        let service = SystemWallpaper.Service(displays: { [] }, showsStillPictures: { true }, picture: { _ in nil }, set: { _, _ in })
        return LockScreen(provider: provider, defaults: defaults, systemWallpaper: SystemWallpaper(defaults: defaults, service: service), openSettings: {})
    }
}
