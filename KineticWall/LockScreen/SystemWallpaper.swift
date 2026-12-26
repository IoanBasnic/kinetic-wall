import AppKit

/// The wallpaper of macOS itself, which lies below ours. The app remembers it before the user replaces it, and
/// brings it back.
struct SystemWallpaper {
    /// A still picture. macOS lets apps choose only these.
    nonisolated struct Picture: Codable, Equatable, Sendable {
        let path: String
        var scaling: Int?
        var allowsClipping: Bool?
    }

    /// What was there before.
    nonisolated struct Original: Codable, Equatable, Sendable {
        /// By display. Empty if it was one of Apple's moving wallpapers.
        var pictures: [DisplayID: Picture] = [:]
    }

    enum Result: Equatable {
        case restored
        /// Only the user can do it, in System Settings.
        case onlyByHand
    }

    /// The functions of macOS that this uses. Tests replace them.
    struct Service {
        var displays: @MainActor () -> [Display] = Display.connected
        /// Whether macOS shows still pictures and nothing else.
        var showsStillPictures: @MainActor () -> Bool = { SystemWallpaper.showsStillPictures(WallpaperExtension.choices) }
        var picture: @MainActor (Display) -> Picture? = SystemWallpaper.picture
        var set: @MainActor (Picture, Display) throws -> Void = SystemWallpaper.set
    }

    private static let key = "systemWallpaper"
    private let defaults: UserDefaults
    private let service: Service

    init(defaults: UserDefaults = .standard, service: Service = Service()) {
        (self.defaults, self.service) = (defaults, service)
    }

    /// Notes what macOS shows now.
    func remember() {
        var original = Original()
        if service.showsStillPictures() {
            for display in service.displays() { original.pictures[display.id] = service.picture(display) }
        }
        guard let data = try? JSONEncoder().encode(original) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.key)
    }

    var original: Original? {
        defaults.string(forKey: Self.key).flatMap { try? JSONDecoder().decode(Original.self, from: Data($0.utf8)) }
    }

    /// Brings back what `remember()` has noted.
    func restore() -> Result {
        guard let pictures = original?.pictures, let any = pictures.values.first else { return .onlyByHand }
        for display in service.displays() {
            let picture = pictures[display.id] ?? any
            guard (try? service.set(picture, display)) != nil else { return .onlyByHand }
        }
        return .restored
    }

    // MARK: - macOS

    private static func screen(of display: Display) -> NSScreen? { NSScreen.screens.first { $0.frame == display.frame } }

    private static func picture(on display: Display) -> Picture? {
        guard let screen = screen(of: display), let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let options = NSWorkspace.shared.desktopImageOptions(for: screen)
        return Picture(
            path: url.path(percentEncoded: false), scaling: (options?[.imageScaling] as? NSNumber)?.intValue,
            allowsClipping: (options?[.allowClipping] as? NSNumber)?.boolValue
        )
    }

    private static func set(_ picture: Picture, on display: Display) throws {
        guard let screen = screen(of: display) else { return }
        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        if let scaling = picture.scaling { options[.imageScaling] = NSNumber(value: scaling) }
        if let clipping = picture.allowsClipping { options[.allowClipping] = NSNumber(value: clipping) }
        let file = URL(filePath: picture.path, directoryHint: .notDirectory)
        guard FileManager.default.fileExists(atPath: picture.path) else { throw CocoaError(.fileNoSuchFile) }
        try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: options)
    }

    /// Reads which kinds of wallpaper macOS remembers. If Apple has arranged the file differently, the answer is no,
    /// and the user is asked to do it by hand.
    static func showsStillPictures(_ choices: URL) -> Bool {
        guard let data = try? Data(contentsOf: choices),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) else { return false }
        return providers(in: list, isDesktop: false) == ["com.apple.wallpaper.choice.image"]
    }

    /// The providers named in all parts for the desktop. The parts for the screen saver don't matter.
    private static func providers(in value: Any, isDesktop: Bool) -> Set<String> {
        if let list = value as? [Any] { return list.reduce(into: []) { $0.formUnion(providers(in: $1, isDesktop: isDesktop)) } }
        guard let entries = value as? [String: Any] else { return [] }
        var names: Set<String> = []
        if isDesktop, let name = entries["Provider"] as? String { names.insert(name) }
        for (key, value) in entries where key != "Idle" {
            names.formUnion(providers(in: value, isDesktop: isDesktop || key == "Desktop" || key == "Linked"))
        }
        return names
    }
}
