import AVFoundation
import Observation
import OSLog

/// A video that the user is turning into a wallpaper.
@Observable
final class VideoEditor {
    let file: URL
    let details: VideoFile.Details
    var edit: VideoEdit {
        didSet {
            // What was found belongs to the old start and loop point.
            if (edit.start, edit.end) != (oldValue.start, oldValue.end) { loopSearch = nil }
        }
    }

    var title: String
    var creator: String
    var style: WallpaperStyle?
    var mood: Mood?
    /// The moment of the wallpaper that becomes its thumbnail, in seconds. Nil lets the app choose.
    var thumbnailTime: Double?

    enum LoopSearch {
        case running
        case seamless
        /// The jump can be seen, but it is smaller than everywhere else nearby.
        case leastNoticeable
        case tooShort
    }

    private(set) var loopSearch: LoopSearch?
    /// How much is exported, from 0 to 1. Nil while nothing is being saved.
    private(set) var progress: Double?
    /// Why the last attempt failed, in words for the user.
    private(set) var problem: String?

    @ObservationIgnored private(set) lazy var preview = EditPreview(file: file, details: details)
    @ObservationIgnored private var saving: Task<UUID?, any Error>?

    var size: CGSize { CGSize(width: details.width, height: details.height) }

    /// - Parameter aspectRatio: The shape of the display it is made for.
    init(file: URL, details: VideoFile.Details, aspectRatio: Double?) {
        self.file = file
        self.details = details
        // Few people want minutes of video as a wallpaper, and they would take up a lot of space.
        edit = VideoEdit(start: 0, end: details.duration > 60 ? 30 : details.duration, aspectRatio: aspectRatio)
        title = ImportedWallpaper.title(for: file)
        creator = details.creator
    }

    // MARK: - Start and loop point

    enum Edge { case start, end }

    /// Moves the start or the loop point to the nearest whole frame.
    func move(_ edge: Edge, to time: Double) {
        let frame = details.frameDuration.seconds, time = (time / frame).rounded() * frame
        switch edge {
        case .start: edit.setStart(time)
        case .end: edit.setEnd(time, total: details.duration)
        }
    }

    func move(_ edge: Edge, byFrames frames: Int) {
        move(edge, to: (edge == .start ? edit.start : edit.end) + Double(frames) * details.frameDuration.seconds)
    }

    /// Moves both by the same way, so that the length stays the same.
    func moveBoth(toStart time: Double) {
        let frame = details.frameDuration.seconds
        edit.move(toStart: (time / frame).rounded() * frame, total: details.duration)
    }

    /// Where the first or the last frame that is used lies in the original. In its middle, so that rounding
    /// can't pick the one before.
    func frameTime(at edge: Edge) -> Double {
        let half = details.frameDuration.seconds / 2
        return edge == .start ? edit.start + half : edit.end - half
    }

    /// Moves the loop point to where starting over is least noticeable.
    func findLoopPoint() async {
        guard loopSearch != .running else { return }
        loopSearch = .running
        let asked = edit
        do {
            let match = try await LoopFinder.bestEnd(for: asked, of: file, details: details)
            // The user may have gone on in the meantime.
            guard (edit.start, edit.end) == (asked.start, asked.end) else { return }
            if let match { move(.end, to: match.end) }
            loopSearch = match.map { $0.isSeamless ? .seamless : .leastNoticeable } ?? .tooShort
        } catch {
            loopSearch = nil
            problem = error.localizedDescription
        }
    }

    // MARK: - Saving

    /// The moment that the thumbnail will show, in seconds of the wallpaper.
    var thumbnailMoment: Double {
        min(thumbnailTime ?? Thumbnails.usualTime(for: edit.length), max(edit.length - 0.05, 0))
    }

    /// Exports the wallpaper and adds it to the library.
    ///
    /// - Returns: Nil if it was cancelled or failed. `problem` or the library then say why.
    func save(to library: Library) async -> Wallpaper? {
        guard saving == nil else { return nil }
        progress = 0
        problem = nil
        // Otherwise the Mac could fall asleep halfway, or slow the app down while it is in the background.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Saving a wallpaper")
        let task = Task { try await export(to: library) }
        saving = task
        defer {
            (saving, progress) = (nil, nil)
            ProcessInfo.processInfo.endActivity(activity)
        }
        do {
            return try await task.value.flatMap { library.wallpaper($0) }
        } catch is CancellationError {
            return nil
        } catch {
            Logger.library.error("Can't export: \(error)")
            problem = error.localizedDescription
            return nil
        }
    }

    func cancelSaving() { saving?.cancel() }

    func dismissProblem() { problem = nil }

    private func export(to library: Library) async throws -> UUID? {
        // On the disk of the library, where the finished file takes no extra space while it is added. After
        // quitting halfway, macOS cleans up this folder.
        let files = FileManager.default, folder = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: library.videosFolder, create: true
        )
        defer { try? files.removeItem(at: folder) }

        let title = title.allSatisfy(\.isWhitespace) ? ImportedWallpaper.title(for: file) : title
        let result = folder.appending(path: Self.fileName(for: title)), metadata = WallpaperMetadata.items(
            title: title, creator: creator, thumbnailTime: thumbnailTime == nil ? nil : thumbnailMoment
        )
        try await VideoExport.write(
            try await .finished(edit, of: file, details: details), to: result, metadata: metadata
        ) { [weak self] in self?.progress = $0 }

        guard let wallpaper = await library.add([result]).first else { return nil }
        wallpaper.title = title
        wallpaper.creator = creator
        wallpaper.style = style
        wallpaper.mood = mood
        library.save()
        return wallpaper.id
    }

    /// A name that every disk accepts.
    static func fileName(for title: String) -> String {
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return (name.isEmpty ? String(localized: "Wallpaper") : String(name.prefix(80))) + ".mov"
    }
}
