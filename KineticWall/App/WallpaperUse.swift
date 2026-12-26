import Foundation

/// What a wallpaper is for.
enum WallpaperUse: CaseIterable {
    case desktop, lockScreen, both

    var title: String {
        switch self {
        case .desktop: String(localized: "Set Desktop")
        case .lockScreen: String(localized: "Set Lock Screen")
        case .both: String(localized: "Set Both")
        }
    }

    var symbol: String {
        switch self {
        case .desktop: "play.display"
        case .lockScreen: "lock.display"
        case .both: "rectangle.on.rectangle"
        }
    }
}

extension Desktop {
    /// Puts a wallpaper where the user wants it, and nowhere else.
    ///
    /// The first time that the Lock Screen is wanted, this also begins with setting it up.
    func use(_ wallpaper: Wallpaper, for use: WallpaperUse, _ lockScreen: LockScreen) {
        switch use {
        case .desktop:
            if lockScreen.isOn { keepLockScreen() }
            set(wallpaper.choice)
        case .lockScreen:
            setLockScreen(wallpaper)
            lockScreen.begin()
        case .both:
            setLockScreen(nil)
            set(wallpaper.choice)
            lockScreen.begin()
        }
    }
}
