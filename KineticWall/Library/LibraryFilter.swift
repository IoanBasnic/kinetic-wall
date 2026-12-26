import Foundation

/// What the user is looking for. A wallpaper has to meet all conditions that are set.
nonisolated struct LibraryFilter: Equatable {
    var text = ""
    var style: WallpaperStyle?
    var color: ColorFamily?
    var mood: Mood?
    var resolution: ResolutionClass?
    var creator: String?

    var isEmpty: Bool { self == LibraryFilter() }

    /// Whether anything besides the search text is set.
    var hasTraits: Bool {
        var traits = self
        traits.text = ""
        return !traits.isEmpty
    }

    func apply(to wallpapers: [Wallpaper]) -> [Wallpaper] {
        guard !isEmpty else { return wallpapers }
        let words = text.split(whereSeparator: \.isWhitespace)
        return wallpapers.filter { wallpaper in
            (style == nil || wallpaper.style == style)
                && (color == nil || wallpaper.color == color)
                && (mood == nil || wallpaper.mood == mood)
                && (resolution == nil || wallpaper.resolution == nil || wallpaper.resolution == resolution)
                && (creator == nil || wallpaper.creator == creator)
                // Each word may be found in the title or in the name of the creator.
                && words.allSatisfy {
                    wallpaper.title.localizedStandardContains($0) || wallpaper.creator.localizedStandardContains($0)
                }
        }
    }
}
