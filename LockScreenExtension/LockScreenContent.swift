import ColorSync
import Foundation
import notify

/// What the app has prepared for the Lock Screen: this list and, next to it, the pictures and videos.
///
/// The app writes, and the extension only reads. They are two programs, and the extension also runs while
/// the app is closed.
nonisolated struct LockScreenContent: Codable, Equatable, Sendable {
    /// A wallpaper, made ready to be shown.
    struct Item: Codable, Hashable, Sendable {
        /// The names of files in the same folder. Without a video, the wallpaper stays a still picture.
        var still: String
        var video: String?
    }

    /// Raised when the list changes its meaning. An extension doesn't show a list that it doesn't understand.
    static let currentVersion = 2

    var version = Self.currentVersion
    /// For displays without a wallpaper of their own.
    var shared: Item?
    /// By the identifier of the display.
    var displays: [String: Item] = [:]
    var isPausedByUser = false
    var onBattery = BatteryBehavior.reduceQuality
    var playsDespiteReducedMotion = false

    /// - Parameter display: The number that macOS gives the display at the moment.
    func item(for display: UInt32?) -> Item? {
        guard let display else { return shared }
        return Self.identifiers(of: display).lazy.compactMap { displays[$0] }.first ?? shared
    }

    /// The names under which the app may know a display: its UUID, or else its number. See `Display.identify`.
    static func identifiers(of display: UInt32) -> [String] {
        let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue()
        return [uuid.flatMap { CFUUIDCreateString(nil, $0) as String? }, "display-\(display)"].compactMap(\.self)
    }

    var items: Set<Item> { Set(displays.values).union([shared].compactMap(\.self)) }
}

nonisolated extension BatteryBehavior: Codable {}

/// The folder that the app and the extension share.
nonisolated struct LockScreenFolder: Sendable {
    enum Problem: Error, Equatable {
        case unknownVersion(Int)
    }

    let url: URL

    /// In the user's library folder. The same path is in the entitlements of the extension: of all files of
    /// the user, it may read only these.
    ///
    /// - Parameter bundle: The extension.
    static func standard(of bundle: Bundle) -> LockScreenFolder? {
        // Inside the sandbox, the usual functions name the extension's own folder instead of the user's.
        guard let path = bundle.object(forInfoDictionaryKey: "LockScreenFolder") as? String, !path.isEmpty,
              let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        let folder = URL(filePath: String(cString: home), directoryHint: .isDirectory)
            .appending(path: path, directoryHint: .isDirectory)
        return LockScreenFolder(url: folder)
    }

    static let listName = "content.json"
    private var list: URL { file(Self.listName) }

    func file(_ name: String) -> URL { url.appending(path: name, directoryHint: .notDirectory) }

    /// Nil if the app has prepared nothing.
    func read() throws -> LockScreenContent? {
        guard FileManager.default.fileExists(atPath: list.path(percentEncoded: false)) else { return nil }
        let data = try Data(contentsOf: list), decoder = JSONDecoder()
        // The version is checked first, because another one may not even have the same entries.
        let version = try decoder.decode(Version.self, from: data).version
        guard version == LockScreenContent.currentVersion else { throw Problem.unknownVersion(version) }
        return try decoder.decode(LockScreenContent.self, from: data)
    }

    /// Replaces the list in one step, so that the extension never reads half of it.
    func write(_ content: LockScreenContent) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(content).write(to: list, options: .atomic)
    }

    private struct Version: Decodable { let version: Int }
}

/// Tells the extension that the list has changed.
nonisolated enum LockScreenSignal {
    private static func name(_ extensionIdentifier: String) -> String { extensionIdentifier + ".contentDidChange" }

    static func send(to extensionIdentifier: String) { notify_post(name(extensionIdentifier)) }

    /// Calls `action` for every signal, as long as the program runs.
    static func observe(as extensionIdentifier: String, _ action: @escaping @MainActor () -> Void) {
        var token: Int32 = 0
        notify_register_dispatch(name(extensionIdentifier), &token, .main) { _ in MainActor.assumeIsolated { action() } }
    }
}
