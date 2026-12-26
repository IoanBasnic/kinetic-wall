import Foundation
import OSLog

/// The app's identity, kept in one place so it can be renamed.
///
/// To rename the app, change `name` here and the target's product name in the project settings.
/// A test fails if the two differ.
nonisolated enum AppInfo {
    static let name = "KineticWall"

    /// Raised with every version that is given to others, also if its name stays the same.
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    /// Where the app keeps its own files: `~/Library/Application Support/KineticWall`.
    static let supportFolder = URL.applicationSupportDirectory
        .appending(path: name, directoryHint: .isDirectory)

    /// Whether the app was opened right from the disk image that it came in, instead of from Applications.
    ///
    /// macOS then doesn't find the Lock Screen extension and the login item again later. An app that was downloaded and not
    /// moved is run by macOS from a random place, which counts as well.
    static func isOnDiskImage(_ app: URL = Bundle.main.bundleURL) -> Bool {
        app.path(percentEncoded: false).contains("/AppTranslocation/")
            || (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    /// Where the app keeps files it can make again: `~/Library/Caches/KineticWall`.
    static let cacheFolder = URL.cachesDirectory
        .appending(path: name, directoryHint: .isDirectory)
}

nonisolated extension Logger {
    static let engine = Logger(subsystem: Bundle.main.bundleIdentifier ?? AppInfo.name, category: "engine")
    static let library = Logger(subsystem: Bundle.main.bundleIdentifier ?? AppInfo.name, category: "library")
    static let playlists = Logger(subsystem: Bundle.main.bundleIdentifier ?? AppInfo.name, category: "playlists")
    static let connectors = Logger(subsystem: Bundle.main.bundleIdentifier ?? AppInfo.name, category: "connectors")
}
