import Foundation
import OSLog

/// Answers the questions that macOS asks a wallpaper extension.
///
/// Only the first five matter here. The others are about downloads, shuffling and choices that we don't have, so
/// they get a polite "done". macOS asks on its own thread. Each answer reads what it needs and then continues on
/// the main thread.
nonisolated final class WallpaperHandler: NSObject, Sendable {
    typealias Done = @Sendable (NSError?) -> Void
    typealias Answer = @Sendable (NSObject?, NSError?) -> Void

    /// Nil means the ones of the running extension. Tests use their own.
    private let ownSurfaces: LockScreenSurfaces?

    init(surfaces: LockScreenSurfaces? = nil) { ownSurfaces = surfaces }

    @MainActor private var surfaces: LockScreenSurfaces { ownSurfaces ?? .shared }

    private static func failure(_ code: Int) -> NSError { NSError(domain: "KineticWall.LockScreen", code: code) }

    // MARK: - Showing the wallpaper

    /// "Give me something to show in this place."
    @objc(acquireWithId:request:reply:)
    func acquire(_ id: NSObject?, _ request: NSObject?, reply: @escaping Answer) {
        let place = Place(id: id, request: request)
        Logger.lockScreen.notice("macOS wants a surface: \(place.description, privacy: .public)")
        Task { @MainActor [self] in
            let number = await surfaces.surface(for: place)?.number
            let answer = number.flatMap(SurfaceContext.reply)
            reply(answer, answer == nil ? Self.failure(1) : nil)
        }
    }

    /// "The Mac was locked", or unlocked, or the display is dark.
    @objc(updateWithId:request:reply:)
    func update(_ id: NSObject?, _ request: NSObject?, reply: @escaping Done) {
        let place = Place(id: id, request: request)
        Logger.lockScreen.notice("Update: \(place.description, privacy: .public)")
        Task { @MainActor [self] in
            surfaces.update(place)
            reply(nil)
        }
    }

    /// "This place is gone."
    @objc(invalidateWithId:reply:)
    func invalidate(_ id: NSObject?, reply: @escaping Done) {
        let place = Place(id: id, request: nil)
        Task { @MainActor [self] in
            surfaces.remove(place.id)
            reply(nil)
        }
    }

    /// "Give me a still picture for the moment before the surface appears."
    @objc(snapshotWithId:reply:)
    func snapshot(_ id: NSObject?, reply: @escaping Answer) {
        let place = Place(id: id, request: nil)
        Task { @MainActor [self] in
            let picture = await surfaces.still(of: place.id)?.snapshot()
            reply(picture, picture == nil ? Self.failure(2) : nil)
        }
    }

    /// "What do you offer in System Settings?"
    @objc(provideSettingsViewModelsWithContentTypes:reply:)
    func provideSettings(_ contentTypes: NSObject?, reply: @escaping Answer) {
        Task { @MainActor [self] in
            surfaces.contentDidChange()
            let tile = LockScreenTile.smallPicture(of: surfaces.tilePicture).flatMap {
                LockScreenTile.make(provider: Bundle.main.bundleIdentifier ?? "KineticWall", picture: $0)
            }
            Logger.lockScreen.notice("macOS wants our settings tile: \(tile == nil ? "failed" : "sent", privacy: .public)")
            reply(tile, tile == nil ? Self.failure(3) : nil)
        }
    }

    // MARK: - Choices

    @objc(addChoiceRequestWithChoiceRequest:onBehalfOfProcess:reply:)
    func addChoice(_ request: NSObject?, _ process: NSObject?, reply: @escaping Answer) { reply(nil, nil) }

    @objc(removeChoiceRequestWithChoiceRequest:reply:)
    func removeChoice(_ request: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(selectedChoicesDidChangeFor:reply:)
    func choicesChanged(_ choices: NSObject?, reply: @escaping Done) { reply(nil) }

    /// Asked since a version between macOS 26.4 and 27.3.
    @objc(restoreSelectedChoicesFor:reply:)
    func restoreChoices(_ choices: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(migrateSelectedChoiceFor:reply:)
    func migrateChoice(_ choice: NSObject?, reply: @escaping Answer) { reply(nil, nil) }

    @objc(migrateFrom:to:reply:)
    func migrate(_ old: NSObject?, _ new: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(invokeContextMenuActionWithMenuItemID:groupItemID:reply:)
    func menuAction(_ item: NSString?, _ group: NSString?, reply: @escaping Done) { reply(nil) }

    // MARK: - Downloads and shuffling

    @objc(isChoiceDownloadedWith:reply:)
    func isDownloaded(_ choice: NSObject?, reply: @escaping @Sendable (NSNumber?, NSError?) -> Void) { reply(true, nil) }

    @objc(downloadWithChoiceID:reply:)
    func download(_ choice: NSObject?, reply: @escaping Done) -> Progress? { reply(nil); return nil }

    @objc(pauseDownloadFor:reply:)
    func pauseDownload(_ choice: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(resumeDownloadFor:reply:)
    func resumeDownload(_ choice: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(cancelDownloadFor:reply:)
    func cancelDownload(_ choice: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(removeDownloadFor:reply:)
    func removeDownload(_ choice: NSObject?, reply: @escaping Done) { reply(nil) }

    @objc(canSkipShuffledContentWithId:reply:)
    func canSkip(_ id: NSObject?, reply: @escaping @Sendable (Bool, NSError?) -> Void) { reply(false, nil) }

    @objc(skipShuffledContentWithId:reply:)
    func skip(_ id: NSObject?, reply: @escaping Done) { reply(nil) }

    // MARK: - Other messages

    @objc(handleDebugRequestFor:reply:)
    func debug(_ request: NSObject?, reply: @escaping Answer) { reply(nil, nil) }

    @objc(handleNotificationWithNamed:reply:)
    func notification(_ name: NSString?, reply: @escaping Done) { reply(nil) }
}
