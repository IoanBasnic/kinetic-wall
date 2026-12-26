import ExtensionFoundation
import Foundation

/// The small program that draws the Lock Screen.
///
/// It lives inside the app, but macOS starts it by itself, also when the app is closed. This file is the only one
/// in the folder that does not belong to the app as well. The app uses the others to check whether this macOS
/// still fits, and the tests can reach them.
@main
struct LockScreenExtension: AppExtension {
    init() {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        LockScreenSignal.observe(as: identifier) { LockScreenSurfaces.shared.contentDidChange() }
    }

    var configuration: WallpaperConnection { WallpaperConnection() }
}
