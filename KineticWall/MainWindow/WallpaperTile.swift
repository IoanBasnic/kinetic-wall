import SwiftUI

/// One wallpaper in the grid. Plays it while the pointer rests on it, or while it is selected with the keyboard.
///
/// Kept light on purpose. While scrolling, a whole row of tiles has to be made within one frame. With a
/// `NavigationLink` around each tile, one frame in twelve came late.
struct WallpaperTile: View {
    let wallpaper: Wallpaper
    let playingTile: PlayingTile
    let isSelected: Bool
    let open: () -> Void
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WallpaperThumbnail(wallpaper: wallpaper, library: desktop.library)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { extras }
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    if isSelected { RoundedRectangle(cornerRadius: 13).strokeBorder(.tint, lineWidth: 3).padding(-4) }
                }
            Text(wallpaper.title)
                .lineLimit(1)
                .padding(.top, 7)
            Text(wallpaper.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 1)
        }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .onHover { isHovering = $0 }
        // For VoiceOver a tile is one button.
        .accessibilityElement()
        .accessibilityLabel("\(wallpaper.title), \(wallpaper.summary)")
        .accessibilityValue(state)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityActions { UseItems { desktop.use(wallpaper, for: $0, lockScreen) } }
        .accessibilityAction(named: wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
            desktop.library.toggleFavorite(wallpaper)
        }
        // Comes last, so that it belongs to this button for VoiceOver as well.
        .contextMenu { WallpaperMenu(wallpaper: wallpaper) }
    }

    /// What the badges and the heart show to those who can see them.
    private var state: Text {
        var parts: [String] = []
        if !desktop.displays(showing: wallpaper).isEmpty { parts.append(String(localized: "On the desktop")) }
        if desktop.lockScreenWallpaper == wallpaper.id { parts.append(String(localized: "On the Lock Screen")) }
        if wallpaper.isFavorite { parts.append(String(localized: "Favorite")) }
        return Text(verbatim: parts.joined(separator: ", "))
    }

    /// Most tiles have none, so they are only made when needed.
    @ViewBuilder private var extras: some View {
        let isOnDesktop = !desktop.displays(showing: wallpaper).isEmpty, isOnLockScreen = desktop.lockScreenWallpaper == wallpaper.id
        if isHovering || isSelected || isOnDesktop || isOnLockScreen || wallpaper.isFavorite {
            TileExtras(
                wallpaper: wallpaper, playingTile: playingTile, isActive: isHovering || isSelected, isOnDesktop: isOnDesktop, isOnLockScreen: isOnLockScreen
            )
        }
    }
}

/// What appears on top of the picture: the moving preview, the badge and the heart.
private struct TileExtras: View {
    let wallpaper: Wallpaper
    let playingTile: PlayingTile
    /// The pointer or the keyboard is on the tile.
    let isActive: Bool
    let isOnDesktop: Bool
    /// Only if the Lock Screen has a wallpaper of its own.
    let isOnLockScreen: Bool
    @Environment(Library.self) private var library
    @State private var isPlaying = false

    var body: some View {
        Color.clear
            .overlay {
                if isPlaying { WallpaperPreview(file: library.file(of: wallpaper)) }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 6) {
                    if isOnDesktop { UseBadge(text: "On the desktop", symbol: WallpaperUse.desktop.symbol) }
                    if isOnLockScreen { UseBadge(text: "On the Lock Screen", symbol: WallpaperUse.lockScreen.symbol) }
                }
                .padding(8)
            }
            .overlay(alignment: .topTrailing) {
                if isActive || wallpaper.isFavorite {
                    FavoriteButton(wallpaper: wallpaper).buttonStyle(TileButtonStyle()).padding(8)
                }
            }
            .task(id: isActive) {
                // Moving across the grid should not start every video on the way.
                guard isActive, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return isPlaying = false }
                playingTile.replace { isPlaying = false }
                isPlaying = true
            }
            .onDisappear { isPlaying = false }
    }
}

/// Makes sure that only one tile of a grid plays. macOS doesn't always report that the pointer left a tile.
final class PlayingTile {
    private var stop: () -> Void = {}

    /// Stops the tile that has been playing.
    ///
    /// - Parameter stop: Stops the new one when it is the turn of another tile.
    func replace(stop: @escaping () -> Void) {
        self.stop()
        self.stop = stop
    }
}

/// The still picture of a wallpaper, or its main color until the picture has loaded. Fills the space it
/// gets, so it has to be clipped.
struct WallpaperThumbnail: View {
    private let wallpaper: Wallpaper
    private let library: Library
    @State private var image: CGImage?

    init(wallpaper: Wallpaper, library: Library) {
        self.wallpaper = wallpaper
        self.library = library
        // While scrolling, the picture is usually ready, and the tile doesn't have to change a second time.
        _image = State(initialValue: library.thumbnails.imageInMemory(of: wallpaper.id))
    }

    var body: some View {
        Color(red: wallpaper.red, green: wallpaper.green, blue: wallpaper.blue)
            .overlay {
                if let image = image ?? library.thumbnails.imageInMemory(of: wallpaper.id) {
                    Image(decorative: image, scale: 2)
                        .resizable()
                        .scaledToFill()
                }
            }
            .task {
                guard image == nil else { return }
                image = await library.thumbnails.image(of: wallpaper.id, from: library.file(of: wallpaper))
            }
            // Before macOS 27, tiles stay in memory after they scroll away, and would keep their pictures.
            .onDisappear { image = nil }
    }
}

private struct UseBadge: View {
    let text: LocalizedStringKey
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .padding(6)
            .background(.black.opacity(0.55), in: .circle)
            .help(text)
    }
}

/// A white symbol that is readable on any picture.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .padding(6)
            .background(.black.opacity(configuration.isPressed ? 0.8 : 0.55), in: .circle)
    }
}

struct FavoriteButton: View {
    let wallpaper: Wallpaper
    @Environment(Library.self) private var library

    var body: some View {
        Button(
            wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites",
            systemImage: wallpaper.isFavorite ? "heart.fill" : "heart"
        ) {
            library.toggleFavorite(wallpaper)
        }
        .help(wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }
}

/// Everything that can be done with a wallpaper, for its context menu.
struct WallpaperMenu: View {
    let wallpaper: Wallpaper
    @Environment(Library.self) private var library
    @Environment(WallpaperEngine.self) private var engine
    @Environment(Navigation.self) private var navigation

    var body: some View {
        WallpaperUseItems(wallpaper: wallpaper)
        Divider()
        FavoriteButton(wallpaper: wallpaper)
        AddToPlaylistMenu(wallpaper: wallpaper)
        if !wallpaper.isScene {
            Button("Edit a Copy…", systemImage: Page.creator.symbol) {
                Task { await navigation.edit(wallpaper, in: library, for: engine.displays.first) }
            }
            Button("Show in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([library.file(of: wallpaper)])
            }
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { navigation.itemToDelete = .wallpaper(wallpaper) }
    }
}
