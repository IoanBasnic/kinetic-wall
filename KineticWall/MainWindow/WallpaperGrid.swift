import SwiftData
import SwiftUI

/// The wallpapers of the library, or only the favorites, with search and filters.
struct WallpaperGrid: View {
    private let page: Page
    @Environment(Navigation.self) private var navigation
    @Environment(Library.self) private var library
    @Query private var wallpapers: [Wallpaper]
    @State private var filter = LibraryFilter()
    @State private var playingTile = PlayingTile()
    private static let layout = GridLayout(minimum: 240, maximum: 340, spacing: 20, lineSpacing: 22)

    init(page: Page) {
        self.page = page
        _wallpapers = Query(filter: page == .favorites ? #Predicate { $0.isFavorite } : nil, sort: Library.order)
    }

    var body: some View {
        let found = filter.apply(to: wallpapers)
        SelectableGrid(wallpapers: found, layout: Self.layout) { before, visible in
            library.prepareThumbnails(of: Self.upcoming(in: found, before: before, visible: visible))
        } open: { wallpaper in
            navigation.path = [.wallpaper(wallpaper)]
        } tile: { wallpaper, isSelected, open in
            WallpaperTile(wallpaper: wallpaper, playingTile: playingTile, isSelected: isSelected, open: open)
        }
        .safeAreaBar(edge: .top) {
            if !wallpapers.isEmpty { FilterBar(filter: $filter, creators: creators) }
        }
        .overlay {
            if wallpapers.isEmpty {
                emptyLibrary
            } else if found.isEmpty {
                ContentUnavailableView {
                    Label("No Matches", systemImage: "magnifyingglass")
                } description: {
                    Text("No wallpaper meets all conditions.")
                } actions: {
                    Button("Show All") { filter = LibraryFilter() }
                }
            }
        }
        .searchable(text: $filter.text, prompt: "Title or creator")
        .navigationTitle(page.title)
        .navigationSubtitle(filter.isEmpty ? "\(wallpapers.count) wallpapers" : "\(found.count) of \(wallpapers.count) wallpapers")
        .toolbar {
            Button("Add Videos…", systemImage: "plus") { navigation.isChoosingVideos = true }
        }
    }

    /// The wallpapers that will scroll into view next, the nearest first.
    static func upcoming<Item>(in wallpapers: [Item], before: Range<Int>, visible: Range<Int>) -> [Item] {
        let count = 30
        return visible.lowerBound < before.lowerBound
            ? wallpapers.prefix(visible.lowerBound).suffix(count).reversed()
            : Array(wallpapers.dropFirst(visible.upperBound).prefix(count))
    }

    private var creators: [String] {
        Set(wallpapers.lazy.map(\.creator)).subtracting([""]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    @ViewBuilder private var emptyLibrary: some View {
        if page == .favorites {
            ContentUnavailableView {
                Label("No Favorites", systemImage: "heart")
            } description: {
                Text("Click the heart on a wallpaper to find it here.")
            }
        } else {
            ContentUnavailableView {
                Label("No Wallpapers", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("Drop MP4 or MOV videos here, or choose them. There are also scenes that come with \(AppInfo.name).")
            } actions: {
                Button("Add Videos…") { navigation.isChoosingVideos = true }
                Button("Discover Scenes") { navigation.page = .discover }
                Button("Show Connectors") { navigation.page = .connectors }
            }
        }
    }
}
