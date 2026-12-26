import SwiftUI

/// The three things that a wallpaper can be used for, as entries of a menu.
struct UseItems: View {
    let apply: (WallpaperUse) -> Void

    var body: some View {
        ForEach(WallpaperUse.allCases, id: \.self) { use in
            Button(use.title, systemImage: use.symbol) { apply(use) }
        }
    }
}

/// The same for a wallpaper in the library. With several displays, each desktop can be chosen on its own.
struct WallpaperUseItems: View {
    let wallpaper: Wallpaper
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen

    var body: some View {
        if desktop.engine.displays.count > 1 {
            Menu(WallpaperUse.desktop.title, systemImage: WallpaperUse.desktop.symbol) {
                DisplayItems(item: wallpaper.choice) { if lockScreen.isOn { desktop.keepLockScreen() } }
            }
            ForEach([WallpaperUse.lockScreen, .both], id: \.self) { use in
                Button(use.title, systemImage: use.symbol) { desktop.use(wallpaper, for: use, lockScreen) }
            }
        } else {
            UseItems { desktop.use(wallpaper, for: $0, lockScreen) }
        }
    }
}

/// The main button of a wallpaper. It asks what the wallpaper is for.
struct SetWallpaperMenu<Items: View>: View {
    @ViewBuilder let items: Items

    var body: some View {
        Menu("Set Wallpaper") { items }
            .menuStyle(.button)
            .buttonStyle(.borderedProminent)
            .fixedSize()
            .help("Use it on the desktop, on the Lock Screen, or both")
    }
}
