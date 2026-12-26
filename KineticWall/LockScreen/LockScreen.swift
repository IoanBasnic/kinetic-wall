import AppKit
import Observation
import OSLog

/// The wallpaper on the Lock Screen: whether the user wants it, and what is still missing.
///
/// It is off until the user turns it on, here or by choosing it in System Settings.
@Observable
final class LockScreen {
    enum Status: Equatable {
        case off
        /// The user still has to choose it in System Settings.
        case waitingForChoice
        case active
    }

    /// Whether the user wants it. Remembered between launches.
    private(set) var isOn: Bool
    /// Whether macOS shows it. The user can change that in System Settings at any time.
    private(set) var isChosen: Bool
    /// What went wrong, in words for the user.
    private(set) var problem: String?
    /// Set when the user has to bring the earlier wallpaper back in System Settings.
    private(set) var needsHand = false
    /// Why it can't work on this Mac, in words for the user.
    let obstacle: String?
    /// Whether the user is being led through the one step that only they can do.
    var isGuiding = false
    /// Set after an update of the app, until the user has answered. macOS may still use the extension of the version before.
    private(set) var needsRestart = false

    @ObservationIgnored private let provider: any LockScreenProvider
    @ObservationIgnored private let systemWallpaper: SystemWallpaper
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let openSettings: @MainActor () -> Void
    @ObservationIgnored private let build: String
    @ObservationIgnored private var wish = LockScreenWish()
    /// What was prepared last, or at least tried.
    @ObservationIgnored private var attempted: LockScreenWish?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var watcher: AnyObject?
    /// Set when the user has turned it off while macOS still showed it. Then it must not turn itself on again.
    @ObservationIgnored private var staysOff: Bool {
        didSet { if staysOff != oldValue { defaults.set(staysOff, forKey: Self.staysOffKey) } }
    }

    private static let isOnKey = "showsOnLockScreen"
    private static let staysOffKey = "staysOffLockScreen"
    private static let buildKey = "lockScreenBuild"

    /// The parameters exist for tests. The app uses the defaults.
    init(
        provider: any LockScreenProvider = WallpaperExtension(), defaults: UserDefaults = .standard,
        systemWallpaper: SystemWallpaper? = nil, build: String = AppInfo.build,
        openSettings: @escaping @MainActor () -> Void = LockScreen.openWallpaperSettings
    ) {
        self.provider = provider
        self.defaults = defaults
        self.systemWallpaper = systemWallpaper ?? SystemWallpaper(defaults: defaults)
        self.openSettings = openSettings
        self.build = build
        obstacle = provider.obstacle
        isOn = defaults.bool(forKey: Self.isOnKey)
        isChosen = provider.isChosen
        staysOff = defaults.bool(forKey: Self.staysOffKey)
        needsHand = staysOff && isChosen
    }

    /// Notices from now on what the user chooses in System Settings.
    func followChoice() {
        watcher = provider.watchChoice { [weak self] in self?.refresh() }
        refresh()
        needsRestart = status == .active && defaults.string(forKey: Self.buildKey) != build
    }

    /// Turns it on if necessary. The first time, the user is led through the rest.
    func begin() {
        turn(on: true)
        if status != .active { isGuiding = true }
    }

    var status: Status {
        if !isOn || obstacle != nil { return .off }
        return isChosen ? .active : .waitingForChoice
    }

    /// Turning it off also brings back the earlier wallpaper of macOS.
    func turn(on: Bool) {
        guard on != isOn else { return }
        guard on else { return restoreOriginal() }
        guard obstacle == nil else { return }
        (needsHand, staysOff) = (false, false)
        refresh()
        setOn(true)
        if isChosen { noteBuild() }
        prepare()
    }

    /// Goes back to the time before this was turned on. No file of macOS was changed, so there is none to repair.
    func restoreOriginal() {
        setOn(false)
        needsRestart = false
        if provider.isChosen {
            // macOS needs a moment to change it. Until then, it still counts as chosen.
            staysOff = true
            if systemWallpaper.restore() == .onlyByHand {
                needsHand = true
                openSettings()
            }
        }
        preparation?.cancel()
        attempted = nil
        problem = nil
        do {
            try provider.clear()
        } catch {
            problem = error.localizedDescription
        }
        refresh()
        // macOS needs a moment to note the change.
        Task {
            try? await Task.sleep(for: .seconds(2))
            refresh()
        }
    }

    func openSystemSettings() { openSettings() }

    /// To be called only after the user has agreed, because it restarts a part of macOS.
    func restartService() {
        do {
            try provider.restartService()
            problem = nil
            skipRestart()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// The user doesn't want to restart it now. They are not asked again until the next update.
    func skipRestart() {
        needsRestart = false
        noteBuild()
    }

    private func noteBuild() { defaults.set(build, forKey: Self.buildKey) }

    /// Finds out again whether macOS shows it.
    func refresh() {
        let now = provider.isChosen
        if now != isChosen {
            isChosen = now
            // macOS has just started the extension of this version.
            if now { noteBuild() }
        }
        if now {
            guard !isOn, !staysOff, obstacle == nil else { return }
            // Whoever chooses it in System Settings wants to see it.
            Logger.lockScreen.notice("Chosen in System Settings, so it is turned on")
            setOn(true)
            noteBuild()
            prepare()
        } else {
            (needsHand, staysOff) = (false, false)
            // This is what comes back when ours is turned off one day.
            systemWallpaper.remember()
        }
    }

    /// Called whenever something may have changed on the desktop. Does nothing if it is the same as before.
    func show(_ wish: LockScreenWish) {
        self.wish = wish
        prepare()
    }

    /// Waits until everything is prepared. For tests.
    func finishPreparing() async { await preparation?.value }

    private func setOn(_ isOn: Bool) {
        self.isOn = isOn
        defaults.set(isOn, forKey: Self.isOnKey)
    }

    private func prepare() {
        // What failed once is not tried again until something changes.
        guard isOn, obstacle == nil, wish != attempted else { return }
        attempted = wish
        preparation?.cancel()
        preparation = Task { [wish] in
            do {
                try await provider.show(wish)
                guard !Task.isCancelled else { return }
                problem = nil
            } catch {
                guard !Task.isCancelled else { return }
                Logger.lockScreen.error("The Lock Screen can't be prepared: \(error)")
                problem = error.localizedDescription
            }
        }
    }

    static func openWallpaperSettings() {
        guard let page = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") else { return }
        NSWorkspace.shared.open(page)
    }
}
