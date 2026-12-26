import AppKit
import OSLog

/// Everything the extension shows: one surface for each place that macOS asks for.
///
/// On the desktop it is a still picture, because the app's own window covers it there. The video plays only while
/// the Mac is locked, when the app has paused its own. So only one of the two decodes.
final class LockScreenSurfaces {
    /// A Mac that stays locked for hours, with a display that never sleeps, should not play forever.
    static let longestPlayback = Duration.seconds(30 * 60)

    static let shared = LockScreenSurfaces(folder: .standard(of: .main))

    private let folder: LockScreenFolder?
    private let power: @MainActor () -> SystemState
    private let isDisplayOn: (UInt32) -> Bool
    private let now: () -> ContinuousClock.Instant
    private let closingDelay: Duration
    private var content = LockScreenContent()
    private var places: [String: Place] = [:]
    private var surfaces: [String: LockScreenSurface] = [:]
    /// Places that macOS no longer needs. They stay for a moment, because it often asks for the same one again.
    private var removals: [String: Task<Void, Never>] = [:]
    private var pictures: [String: LockScreenPicture] = [:]
    /// Looks at the power supply and the displays while a video plays.
    private var watch: Task<Void, Never>?
    private var playingSince: ContinuousClock.Instant?

    /// The parameters exist for tests. The extension uses the defaults.
    init(
        folder: LockScreenFolder?, power: @escaping @MainActor () -> SystemState = LockScreenSurfaces.powerState,
        isDisplayOn: @escaping (UInt32) -> Bool = { CGDisplayIsActive($0) != 0 && CGDisplayIsAsleep($0) == 0 },
        now: @escaping () -> ContinuousClock.Instant = { .now }, closingDelay: Duration = .seconds(5)
    ) {
        (self.folder, self.power, self.isDisplayOn, self.now, self.closingDelay) = (folder, power, isDisplayOn, now, closingDelay)
        readContent()
    }

    static func powerState() -> SystemState {
        let process = ProcessInfo.processInfo
        return SystemState(
            isOnBattery: PowerSource.isLimited, isLowPowerModeOn: process.isLowPowerModeEnabled, heat: process.thermalState,
            reducesMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }

    // MARK: - Answers for macOS

    /// The surface for a place, or nil if this macOS works differently.
    func surface(for place: Place) async -> LockScreenSurface? {
        places[place.id] = place
        removals.removeValue(forKey: place.id)?.cancel()
        if surfaces[place.id] == nil {
            readContent()
            var item = item(for: place), still = await picture(item)
            // The app may have prepared something else while the picture was read.
            while item != self.item(for: place) {
                item = self.item(for: place)
                still = await picture(item)
            }
            guard let still else { return nil }
            // macOS may have asked for the same place twice in the meantime.
            if surfaces[place.id] == nil {
                surfaces[place.id] = LockScreenSurface(
                    place: place, still: still, video: video(of: item), closingDelay: closingDelay
                )
            }
        }
        updatePlayback()
        return surfaces[place.id]
    }

    func update(_ place: Place) {
        let isNewlyLocked = place.isLocked && places[place.id]?.isLocked != true
        // An update can arrive while the surface is still being made. It then starts out right.
        places[place.id] = place
        if let size = place.size { surfaces[place.id]?.resize(to: size) }
        // macOS freezes the extension while nothing happens here. It may not have heard of a new wallpaper yet.
        if isNewlyLocked { contentDidChange() } else { updatePlayback() }
    }

    func remove(_ id: String) {
        removals[id]?.cancel()
        removals[id] = Task {
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            removals[id] = nil
            places[id] = nil
            surfaces.removeValue(forKey: id)?.close()
        }
    }

    /// The still picture of a place, or of the shared wallpaper if the place is unknown.
    func still(of id: String) async -> LockScreenPicture? { await picture(places[id].map(item) ?? content.shared) }

    /// The picture for System Settings.
    var tilePicture: URL? { (content.shared ?? content.items.first).flatMap { folder?.file($0.still) } }

    // MARK: - What to show

    /// Called when the app has prepared something else.
    func contentDidChange() {
        readContent()
        for id in surfaces.keys { Task { await showContent(in: id) } }
        updatePlayback()
    }

    private func showContent(in id: String) async {
        guard let item = places[id].map(item), let still = await picture(item) else { return }
        // If something newer came in the meantime, it is already on its way.
        guard item == places[id].map(self.item) else { return }
        surfaces[id]?.show(still, video: video(of: item))
    }

    private func readContent() {
        do {
            let read = try folder?.read()
            content = read ?? LockScreenContent()
            Logger.lockScreen.notice("Prepared by the app: \(read.map { "\($0.items.count)" } ?? "nothing", privacy: .public)")
        } catch {
            Logger.lockScreen.error("The prepared wallpapers can't be read: \(error)")
            content = LockScreenContent()
        }
        let used = Set(content.items.map(\.still))
        pictures = pictures.filter { used.contains($0.key) }
    }

    private func item(for place: Place) -> LockScreenContent.Item? {
        content.item(for: place.display)
    }

    private func video(of item: LockScreenContent.Item?) -> URL? { item?.video.flatMap { folder?.file($0) } }

    private func picture(_ item: LockScreenContent.Item?) async -> LockScreenPicture? {
        guard let item, let folder else { return .placeholder() }
        if let picture = pictures[item.still] { return picture }
        do {
            let picture = try await LockScreenPicture.load(folder.file(item.still))
            pictures[item.still] = picture
            return picture
        } catch {
            Logger.lockScreen.error("A still picture can't be read: \(error)")
            return .placeholder()
        }
    }

    // MARK: - Playback

    private func isBright(_ place: Place) -> Bool { !place.isSuspended && place.display.map(isDisplayOn) ?? true }

    private func updatePlayback() {
        // Dark time doesn't count, so the video plays again for everyone who returns to the Mac.
        if !places.values.contains(where: { $0.isLocked && isBright($0) }) { playingSince = nil }
        let isTimeUp = playingSince.map { now() - $0 > Self.longestPlayback } ?? false

        var isPlaying = false
        for (id, surface) in surfaces {
            guard let place = places[id] else { continue }
            var system = power()
            system.isLocked = place.isLocked
            system.isDisplayAsleep = !isBright(place)
            if content.playsDespiteReducedMotion { system.reducesMotion = false }
            let playback = place.isPreview || isTimeUp ? .paused : PlaybackPolicy.lockScreenPlayback(
                isPausedByUser: content.isPausedByUser, system: system, onBattery: content.onBattery
            )
            surface.setPlayback(playback)
            isPlaying = isPlaying || playback > .paused
        }
        if isPlaying, playingSince == nil { playingSince = now() }
        // macOS says when the Mac is locked and when it puts the display to sleep. The power supply it doesn't
        // mention, nor a display that is switched off with its own button.
        guard places.values.contains(where: { $0.isLocked && !$0.isSuspended }) else {
            watch?.cancel()
            watch = nil
            return
        }
        if watch == nil {
            watch = Task { [weak self] in
                while (try? await Task.sleep(for: .seconds(1))) != nil { self?.updatePlayback() }
            }
        }
    }
}
