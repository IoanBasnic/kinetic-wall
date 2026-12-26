import Foundation

/// What a wallpaper shows. Chosen by the user.
nonisolated enum WallpaperStyle: String, CaseIterable, Sendable {
    case nature, city, space, abstract, animation, games, people, other
}

/// How a wallpaper feels. Chosen by the user.
nonisolated enum Mood: String, CaseIterable, Sendable {
    case calm, cheerful, cozy, dreamy, energetic, focused, dark
}

/// The main color of a wallpaper, by name. Found automatically, see `DominantColor`.
nonisolated enum ColorFamily: String, CaseIterable, Sendable {
    case red, orange, yellow, green, teal, blue, purple, pink, brown, black, gray, white
}

/// Groups sizes the way people talk about them.
nonisolated enum ResolutionClass: String, CaseIterable, Sendable {
    case upTo1080p, around1440p, atLeast4K

    /// Looks at the longer side, so that upright videos count the same.
    init(width: Int, height: Int) {
        switch max(width, height) {
        case 3840...: self = .atLeast4K
        case 2560...: self = .around1440p
        default: self = .upTo1080p
        }
    }
}
