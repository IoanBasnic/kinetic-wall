import Foundation

/// A wallpaper that the app draws itself, instead of playing a video. All of them react to the pointer.
///
/// The raw values are stored in the library, so they must never change.
nonisolated enum WallpaperScene: String, CaseIterable, Sendable {
    /// Colors that flow into each other.
    case drift
    /// Lights above a meadow at dusk.
    case fireflies
    /// A wet street at night.
    case rain
}

nonisolated extension WallpaperScene {
    /// How often a scene is drawn. Each frame costs power, so none is drawn more often than its movement needs.
    func framesPerSecond(_ playback: Playback) -> Int {
        switch (self, playback) {
        case (_, .paused): 0
        case (.drift, .reduced): 15
        case (.fireflies, .reduced): 20
        case (.rain, .reduced): 30
        case (.drift, .full), (.fireflies, .full): 30
        case (.rain, .full): 60
        }
    }

    /// How finely it is drawn. A Retina display has two pixels for each point, but on a whole display, soft
    /// shapes don't need them. In a small preview they do. Otherwise the pixels could be counted.
    ///
    /// - Parameter height: The height of the display or preview in points.
    func pixelsPerPoint(height: Double) -> Double {
        switch self {
        case .drift: min(max(540 / height, 0.5), 2)
        case .fireflies, .rain: min(max(1080 / height, 1), 2)
        }
    }

    /// All movements repeat after this many seconds. If the time grew for days, its decimal places would no
    /// longer fit into the numbers that the graphics chip uses, and the scene would start to jerk.
    static let loop = 900.0

    /// A new scene begins here, with the picture that is also its thumbnail.
    static let startTime = 12.0

    /// What is drawn, from back to front.
    var layers: [SceneLayer] {
        switch self {
        case .drift: DriftScene.layers
        case .fireflies: FirefliesScene.layers
        case .rain: RainScene.layers
        }
    }

    /// The program for the graphics chip, in the Metal Shading Language.
    var shader: String {
        let own = switch self {
        case .drift: DriftScene.shader
        case .fireflies: FirefliesScene.shader
        case .rain: RainScene.shader
        }
        return SceneShader.common + "\n" + own
    }
}

// MARK: - In the library

nonisolated extension WallpaperScene {
    enum Problem: LocalizedError, Equatable {
        case unknown(name: String)

        var errorDescription: String? {
            switch self {
            case .unknown(let name): String(localized: "The scene “\(name)” needs a newer version of \(AppInfo.name).")
            }
        }
    }

    private static let fileExtension = ".scene"

    /// Where a video has its video, a scene has a small file. Its name says which scene it is, for example
    /// `rain.scene`. The content is an empty list of settings, because there are none so far.
    var fileName: String { rawValue + Self.fileExtension }

    static func isScene(fileName: String) -> Bool { fileName.hasSuffix(fileExtension) }

    init(fileName: String) throws {
        let name = String(fileName.dropLast(Self.fileExtension.count))
        guard Self.isScene(fileName: fileName), let scene = WallpaperScene(rawValue: name) else {
            throw Problem.unknown(name: name)
        }
        self = scene
    }

    /// Writes its file into a folder.
    func write(to folder: URL) throws -> URL {
        let file = folder.appending(path: fileName, directoryHint: .notDirectory)
        try Data("{}\n".utf8).write(to: file)
        return file
    }

    /// What it is found under, until the user chooses something else.
    var style: WallpaperStyle {
        switch self {
        case .drift: .abstract
        case .fireflies: .nature
        case .rain: .city
        }
    }

    var mood: Mood {
        switch self {
        case .drift: .dreamy
        case .fireflies: .calm
        case .rain: .cozy
        }
    }

    /// Chosen by eye. In the rain, the few city lights would count more than the night.
    var color: DominantColor {
        switch self {
        case .drift: DominantColor(family: .blue, red: 0.08, green: 0.38, blue: 0.62)
        case .fireflies: DominantColor(family: .blue, red: 0.05, green: 0.10, blue: 0.19)
        case .rain: DominantColor(family: .black, red: 0.03, green: 0.03, blue: 0.05)
        }
    }
}

/// One part of a scene: a shape that is drawn once or many times, each copy a little different.
nonisolated struct SceneLayer: Sendable {
    /// The function that places the corners of the shape.
    let vertex: String
    /// The function that colors its pixels.
    let fragment: String
    /// The number of corners. They form a strip of triangles.
    var corners = 4
    /// How many copies there are for a square display. A wide one has more. Nil draws the shape once.
    var copies: Int?
}
