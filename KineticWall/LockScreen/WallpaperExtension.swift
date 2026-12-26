import AppKit
import OSLog

/// Shows the wallpaper through an extension of ours, which macOS starts by itself.
///
/// No file of macOS is changed. The user chooses the extension in System Settings like any other wallpaper.
struct WallpaperExtension: LockScreenProvider {
    let obstacle: String?
    private let identifier: String
    private let folder: LockScreenFolder?
    /// Where macOS remembers the chosen wallpapers. The app only reads it.
    private let choices: URL

    static let choices = URL.libraryDirectory
        .appending(path: "Application Support/com.apple.wallpaper/Store/Index.plist", directoryHint: .notDirectory)

    init(of app: Bundle = .main) {
        let bundle = Bundle(url: app.bundleURL.appending(path: "Contents/Extensions/KineticWallLockScreen.appex"))
        let folder = bundle.flatMap(LockScreenFolder.standard)
        guard let identifier = bundle?.bundleIdentifier, folder != nil else {
            self.init(
                identifier: "", folder: nil, choices: Self.choices,
                obstacle: String(localized: "A part of \(AppInfo.name) is missing. Install the app again.")
            )
            return
        }
        self.init(
            identifier: identifier, folder: folder, choices: Self.choices,
            obstacle: Self.obstacle(WallpaperInterface.differences())
        )
    }

    /// For tests.
    init(identifier: String, folder: LockScreenFolder?, choices: URL, obstacle: String? = nil) {
        (self.identifier, self.folder, self.choices, self.obstacle) = (identifier, folder, choices, obstacle)
    }

    /// What to tell the user if this macOS is not the one that the extension was made for.
    static func obstacle(_ differences: [String]) -> String? {
        guard !differences.isEmpty else { return nil }
        Logger.lockScreen.error("This macOS is different: \(differences.joined(separator: ", "), privacy: .public)")
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let numbers = [version.majorVersion, version.minorVersion, version.patchVersion].map(String.init).joined(separator: ".")
        return String(localized: """
            This doesn’t work with macOS \(numbers) yet, because Apple has changed something there. The wallpaper on \
            your desktop is not affected.
            """)
    }

    var isChosen: Bool {
        guard !identifier.isEmpty, let choices = try? Data(contentsOf: choices) else { return false }
        // Looking for the name is enough, and it still works if Apple arranges the file differently.
        return choices.range(of: Data(identifier.utf8)) != nil
    }

    /// macOS replaces the file with every change.
    func watchChoice(_ action: @escaping @MainActor () -> Void) -> AnyObject? {
        FolderWatcher(choices.deletingLastPathComponent(), action: action)
    }

    func show(_ wish: LockScreenWish) async throws {
        guard let folder else { return }
        let displaySize = NSScreen.screens.map { $0.convertRectToBacking($0.frame).size }
            .max { $0.width * $0.height < $1.width * $1.height } ?? CGSize(width: 2560, height: 1600)
        let preparation = LockScreenPreparation(folder: folder, displaySize: displaySize)
        let content = try await preparation.prepare(wish)
        try Task.checkCancellation()
        try folder.write(content)
        LockScreenSignal.send(to: identifier)
        preparation.removeUnused(keeping: content)
    }

    /// Ends it. macOS starts it again by itself.
    func restartService() throws {
        let program = Process()
        program.executableURL = URL(filePath: "/usr/bin/killall")
        program.arguments = ["WallpaperAgent"]
        try program.run()
    }

    func clear() throws {
        guard let folder, FileManager.default.fileExists(atPath: folder.url.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: folder.url)
        LockScreenSignal.send(to: identifier)
    }
}
