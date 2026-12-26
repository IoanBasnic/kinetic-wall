import Foundation
import SwiftData

/// A video or scene in the library.
///
/// The traits are stored as text. A name that a later version no longer knows then reads as nil,
/// where a stored enum would crash.
@Model
final class Wallpaper {
    @Attribute(.unique) var id: UUID
    var title: String
    var creator: String
    var isFavorite: Bool
    var added: Date

    private var styleName: String?
    private var moodName: String?
    private var colorName: String?

    /// The average of the pixels that make up the main color, from 0 to 1.
    private(set) var red: Double
    private(set) var green: Double
    private(set) var blue: Double

    /// The name of its file inside its folder in the library.
    private(set) var fileName: String
    private(set) var fileSize: Int
    /// A scene has the size of the display it is on, and no end. For it, these four are 0.
    private(set) var width: Int
    private(set) var height: Int
    /// In seconds.
    private(set) var duration: Double
    private(set) var frameRate: Double

    /// Where it was downloaded. Nil for a file that the user added. See `origin`.
    private(set) var source: String?
    private(set) var sourceName: String?
    private(set) var sourcePage: String?

    init(_ imported: ImportedWallpaper, added: Date) {
        id = imported.id
        title = imported.title
        creator = imported.creator
        isFavorite = false
        self.added = added
        styleName = imported.style?.rawValue
        moodName = imported.mood?.rawValue
        colorName = imported.color.family.rawValue
        red = imported.color.red
        green = imported.color.green
        blue = imported.color.blue
        fileName = imported.fileName
        fileSize = imported.fileSize
        width = imported.width
        height = imported.height
        duration = imported.duration
        frameRate = imported.frameRate
        source = imported.origin?.source.absoluteString
        sourceName = imported.origin?.name
        sourcePage = imported.origin?.page?.absoluteString
    }
}

extension Wallpaper {
    var style: WallpaperStyle? {
        get { styleName.flatMap(WallpaperStyle.init) }
        set { styleName = newValue?.rawValue }
    }

    var mood: Mood? {
        get { moodName.flatMap(Mood.init) }
        set { moodName = newValue?.rawValue }
    }

    var color: ColorFamily? {
        get { colorName.flatMap(ColorFamily.init) }
        set { colorName = newValue?.rawValue }
    }

    /// Whether the app draws it itself. Otherwise it is a video.
    var isScene: Bool { WallpaperScene.isScene(fileName: fileName) }

    /// Nil for a scene, which fits every display.
    var resolution: ResolutionClass? { isScene ? nil : ResolutionClass(width: width, height: height) }

    /// Set for a wallpaper that came from a connector.
    var origin: WallpaperOrigin? {
        guard let source = source.flatMap(URL.init) else { return nil }
        return WallpaperOrigin(source: source, name: sourceName ?? "", page: sourcePage.flatMap(URL.init))
    }

    /// Finds everything that came from a connector.
    static var downloaded: Predicate<Wallpaper> { #Predicate { $0.source != nil } }

    /// Finds the wallpapers with a mood.
    static func with(_ mood: Mood) -> Predicate<Wallpaper> {
        let name = mood.rawValue
        return #Predicate { $0.moodName == name }
    }

    /// Finds all scenes.
    static var scenes: Predicate<Wallpaper> {
        let names = WallpaperScene.allCases.map(\.fileName)
        return #Predicate { names.contains($0.fileName) }
    }
}
