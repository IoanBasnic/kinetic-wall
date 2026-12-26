import AppKit
import OSLog

/// Creates the parts of the app that live as long as it runs, and connects them.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Fails if the library can't be opened. The main window then says why.
    let desktop: Result<Desktop, any Error>
    let navigation = Navigation()
    let connections = Connections()
    /// Nil if the library can't be opened.
    let downloads: Downloads?
    let lockScreen = LockScreen()
    /// Set by `KineticWallApp`, because only SwiftUI can open its windows.
    var openMainWindow: () -> Void = {}
    private let engine = WallpaperEngine()
    private var displayMonitor: DisplayMonitor?
    private var systemStateMonitor: SystemStateMonitor?

    override init() {
        let engine = engine
        desktop = Result { Desktop(library: try Library(folder: Self.libraryFolder), engine: engine) }
        downloads = (try? desktop.get()).map { [connections] in Downloads(library: $0.library, connections: connections) }
        super.init()
        if case .failure(let error) = desktop { Logger.library.error("Can't open the library: \(error)") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        displayMonitor = DisplayMonitor { [engine] in engine.displaysDidChange() }
        let systemStateMonitor = SystemStateMonitor { [engine] state in engine.systemDidChange(to: state) }
        engine.systemDidChange(to: systemStateMonitor.state)
        self.systemStateMonitor = systemStateMonitor

        // Unit tests run inside the app. They need neither its window nor its wallpaper.
        guard !Self.isRunningTests else { return }
        if AppInfo.isOnDiskImage() { askToInstall() }
        if case .success(let desktop) = desktop {
            desktop.didUpdate = { [engine, lockScreen] files in
                lockScreen.show(LockScreenWish(
                    wallpapers: files, isPausedByUser: engine.isPaused, onBattery: engine.batteryBehavior,
                    playsDespiteReducedMotion: engine.playsDespiteReducedMotion
                ))
            }
            desktop.restore()
            lockScreen.followChoice()
            navigation.welcomeIfNew()
            Task {
                if await desktop.library.recoverWallpapers() { desktop.restore() }
            }
        }
        // At login only the wallpaper should appear.
        if !LoginItem.launchedApp { openMainWindow() }
        #if DEBUG
        addTrialVideos()
        #endif
    }

    private func askToInstall() {
        let question = NSAlert()
        question.messageText = String(localized: "Put \(AppInfo.name) into Applications First")
        question.informativeText = String(localized: """
            It was opened from its disk image. Drag it into the Applications folder, then open it there. Otherwise it can’t \
            open at login or appear on the Lock Screen.
            """)
        question.addButton(withTitle: String(localized: "Quit"))
        question.addButton(withTitle: String(localized: "Continue Anyway"))
        NSApp.activate()
        if question.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }

    /// Called when the user clicks the Dock icon or opens the app again.
    ///
    /// By default nothing would happen, because AppKit counts the wallpaper as an open window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMainWindow()
        return false
    }

    /// The wallpaper keeps playing, and the menu bar item stays, when the main window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Nothing unfinished ends up in the library, but the user may not know that something is still running.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Self.isRunningTests, downloads?.isBusy == true || navigation.editor?.progress != nil else { return .terminateNow }
        let question = NSAlert()
        question.messageText = String(localized: "Quit While \(AppInfo.name) Is Still Working?")
        question.informativeText = String(localized: "A wallpaper is still being downloaded or saved. If you quit now, you have to start again.")
        question.addButton(withTitle: String(localized: "Keep Working"))
        question.addButton(withTitle: String(localized: "Quit Anyway"))
        NSApp.activate()
        return question.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? desktop.get().library.save()
    }

    // MARK: - Trials

    private static var libraryFolder: LibraryFolder {
        if isRunningTests { return .trial(in: .temporaryDirectory.appending(path: "KineticWallTests-App")) }
        #if DEBUG
        if let trialFolder { return .trial(in: trialFolder) }
        #endif
        return .standard
    }

    #if DEBUG
    /// Keeps a trial away from the real library: `-libraryFolder /tmp/trial`
    private static var trialFolder: URL? {
        UserDefaults.standard.string(forKey: "libraryFolder").map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// Adds videos to the library of a trial and shows the first one: `-videos '("/path/a.mov", "/path/b.mov")'`
    private func addTrialVideos() {
        guard Self.trialFolder != nil, case .success(let desktop) = desktop,
              let paths = UserDefaults.standard.stringArray(forKey: "videos") else { return }
        Task {
            if let first = await desktop.library.add(paths.map { URL(filePath: $0) }).first { desktop.set(first.choice) }
        }
    }
    #endif
}
