import Foundation

/// Looks into a source of wallpapers outside of this Mac.
///
/// To support another service, write a type that does these three things, and add it to `Service`.
/// `docs/CONNECTORS.md` explains it step by step.
///
/// They run in the background, because reading a long answer takes a moment.
nonisolated protocol Connector: Sendable {
    /// All requests go through it.
    var web: Web { get }

    /// Finds wallpapers.
    ///
    /// - Parameters:
    ///   - text: What the user searches for. Empty for a first look around.
    ///   - page: What the page before named as `next`. Nil for the first one.
    @concurrent func wallpapers(matching text: String, page: String?) async throws -> RemotePage

    /// The versions in which a video can be downloaded, the best one first.
    @concurrent func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile]

    /// A video that can be watched without downloading it, preferably a small one. The address may work only for
    /// a while.
    @concurrent func preview(of wallpaper: RemoteWallpaper) async throws -> URL?

    /// How to ask for a picture. Only needed if that takes a key.
    func request(for url: URL) -> URLRequest
}

nonisolated extension Connector {
    func request(for url: URL) -> URLRequest { URLRequest(url: url) }
}

/// A wallpaper that is not on this Mac.
nonisolated struct RemoteWallpaper: Identifiable, Hashable, Sendable {
    /// Unique within its connector.
    let id: String
    /// Always the same for the same video. The library remembers it, to know what was downloaded already.
    let source: URL
    var title: String
    var creator = ""
    var about = ""
    /// A small picture. Without one, the first picture of the video has to do.
    var picture: URL?
    /// Where people can read more about it.
    var page: URL?
    /// Zero if the service doesn't say.
    var width = 0
    var height = 0
    /// In seconds.
    var duration = 0.0
    /// In bytes. Nil if the service says it only for each file.
    var size: Int64?
    /// What it shows, if that is certain.
    var style: WallpaperStyle?
}

nonisolated struct RemotePage: Equatable, Sendable {
    var wallpapers: [RemoteWallpaper] = []
    /// Set if there is more.
    var next: String?
}

/// One version of a video.
nonisolated struct RemoteFile: Hashable, Sendable {
    /// For example "Original" or "1920 × 1080".
    let name: String
    let request: URLRequest
    /// With the ending `mp4` or `mov`.
    let fileName: String
    /// In bytes, if the service says so.
    var size: Int64?

    /// What to suggest: the best one that is not unreasonably large.
    static func suggestion(among files: [RemoteFile]) -> RemoteFile? {
        let reasonable: Int64 = 300_000_000
        return files.first { ($0.size ?? 0) <= reasonable } ?? files.min { ($0.size ?? 0) < ($1.size ?? 0) }
    }

    /// The endings of videos that macOS can play.
    static let endings: Set = ["mp4", "mov", "m4v"]
    static let pictureEndings: Set = ["jpg", "jpeg", "png", "heic", "webp"]

    /// A title as a file name, so that the wallpaper gets it in the library.
    static func fileName(for title: String, ending: String) -> String {
        // `CharacterSet.controlCharacters` would also tear apart emojis that are made of several.
        let letters = title.unicodeScalars.map { letter -> Unicode.Scalar in
            "/:\\".unicodeScalars.contains(letter) || letter.properties.generalCategory == .control ? " " : letter
        }
        // A dot at the beginning would hide the file.
        var name = String(String.UnicodeScalarView(letters)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        // macOS allows 255 bytes, and a single emoji can take 25 of them.
        while name.utf8.count > 200 { name.removeLast() }
        return "\(name.isEmpty ? "Wallpaper" : name).\(ending.isEmpty ? "mp4" : ending.lowercased())"
    }
}
