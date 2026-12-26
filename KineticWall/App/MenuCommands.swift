import SwiftUI

/// The pages in the View menu.
struct PageCommands: View {
    let navigation: Navigation
    let openMainWindow: () -> Void

    var body: some View {
        Divider()
        ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, page in
            Button(page.title) {
                openMainWindow()
                navigation.page = page
            }
            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
        }
        Divider()
        Button("Back", action: navigation.goBack)
            .keyboardShortcut("[")
            .disabled(navigation.path.isEmpty)
    }
}

/// What can be done with the wallpaper that is open, or highlighted in the grid.
struct SelectionCommands: View {
    @FocusedValue(\.wallpaper) private var wallpaper
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen
    @Environment(Navigation.self) private var navigation

    var body: some View {
        ForEach(WallpaperUse.allCases, id: \.self) { use in
            Button(use.title) { if let wallpaper { desktop.use(wallpaper, for: use, lockScreen) } }
                .keyboardShortcut(.return, modifiers: use.keys)
                .disabled(wallpaper == nil)
        }
        Group {
            if let wallpaper {
                FavoriteButton(wallpaper: wallpaper)
            } else {
                Button("Add to Favorites") {}.disabled(true)
            }
        }
        .keyboardShortcut("d")
        Button("Delete…") { navigation.itemToDelete = wallpaper.map(Destination.wallpaper) }
            .keyboardShortcut(.delete)
            .disabled(wallpaper == nil)
    }
}

extension WallpaperUse {
    /// Together with the Return key.
    fileprivate var keys: EventModifiers {
        switch self {
        case .desktop: .command
        case .lockScreen: [.command, .shift]
        case .both: [.command, .option]
        }
    }
}
