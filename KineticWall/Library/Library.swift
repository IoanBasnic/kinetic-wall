import Foundation
import Observation
import OSLog
import SwiftData

/// The user's wallpapers and playlists: adds, finds and deletes them, and looks after their files.
@Observable
final class Library {
    struct Progress: Equatable {
        var done: Int
        var total: Int
    }

    /// The number of wallpapers.
    private(set) var count = 0
    /// Set while wallpapers are being added.
    private(set) var progress: Progress?
    /// What went wrong, in words for the user.
    private(set) var problems: [String] = []

    /// Called with the identifier of each wallpaper and playlist that was deleted.
    @ObservationIgnored var didDelete: (UUID) -> Void = { _ in }
    /// Called after every change to a wallpaper or playlist.
    @ObservationIgnored var didChange: () -> Void = {}
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored let thumbnails: Thumbnails
    @ObservationIgnored private let folder: LibraryFolder
    @ObservationIgnored private let discard: (URL) throws -> Void

    private var context: ModelContext { container.mainContext }

    /// - Parameter discard: How deleted videos leave the library. The app moves them to the Trash.
    init(
        folder: LibraryFolder = .standard,
        discard: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws {
        self.folder = folder
        self.discard = discard
        thumbnails = Thumbnails(folder: folder)
        try folder.create()
        container = try ModelContainer(
            for: Schema(versionedSchema: LibrarySchemaV3.self), migrationPlan: LibraryMigrationPlan.self,
            configurations: ModelConfiguration(url: folder.database, cloudKitDatabase: .none)
        )
        count = try context.fetchCount(FetchDescriptor<Wallpaper>())
    }

    /// Loads the pictures of wallpapers that are about to scroll into view.
    func prepareThumbnails(of upcoming: [Wallpaper]) {
        let missing = upcoming.filter { thumbnails.imageInMemory(of: $0.id) == nil }
        guard !missing.isEmpty else { return }
        thumbnails.prepare(missing.map { ($0.id, file(of: $0)) })
    }

    var videosFolder: URL { folder.videos }

    /// The video, or the file that stands for a scene.
    func file(of wallpaper: Wallpaper) -> URL {
        folder.wallpaperFolder(of: wallpaper.id).appending(path: wallpaper.fileName, directoryHint: .notDirectory)
    }

    // MARK: - Finding

    /// The newest first, as in the main window.
    static let order = [SortDescriptor(\Wallpaper.added, order: .reverse)]

    func wallpaper(_ id: UUID) -> Wallpaper? {
        var request = FetchDescriptor<Wallpaper>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// The wallpaper that follows in the library, starting over at the end.
    func wallpaper(after id: UUID) -> Wallpaper? {
        guard let all = try? context.fetch(FetchDescriptor(sortBy: Self.order)), !all.isEmpty else { return nil }
        let index = all.firstIndex { $0.id == id } ?? -1
        return all[(index + 1) % all.count]
    }

    // MARK: - Changing

    /// Copies videos into the library. Files that can't be used end up in `problems`.
    ///
    /// - Returns: The new wallpapers, in the order of `files`.
    @discardableResult
    func add(_ files: [URL]) async -> [Wallpaper] {
        let start = Date.now
        return await insert(files.enumerated().map { [folder] index, file in
            // Later dates come first in the library, which keeps the order of the files.
            Job(added: start.addingTimeInterval(Double(files.count - index) / 1000)) {
                try await ImportedWallpaper.adding(file, to: folder)
            } fail: { [weak self] error in
                Logger.library.error("Can't add \(file.lastPathComponent, privacy: .private): \(error)")
                self?.report(error, file: file)
            }
        })
    }

    /// Moves a downloaded video into the library.
    func add(download file: URL, named name: String, as wallpaper: RemoteWallpaper, from origin: WallpaperOrigin) async throws -> Wallpaper {
        var problem: (any Error)?
        let added = await insert([Job(added: .now) { [folder] in
            try await ImportedWallpaper.adding(download: file, named: name, as: wallpaper, from: origin, to: folder)
        } fail: { problem = $0 }]).first
        guard let added else { throw problem ?? CancellationError() }
        return added
    }

    /// The wallpaper that was downloaded from there.
    func wallpaper(from source: URL) -> Wallpaper? {
        let address = source.absoluteString
        var request = FetchDescriptor<Wallpaper>(predicate: #Predicate { $0.source == address })
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// Adds a scene of the app to the library, unless it is there already.
    @discardableResult
    func add(_ scene: WallpaperScene) async -> Wallpaper? {
        let scenes = try? context.fetch(FetchDescriptor(predicate: Wallpaper.scenes))
        if let wallpaper = scenes?.first(where: { $0.fileName == scene.fileName }) { return wallpaper }
        return await insert([Job(added: .now) { [folder] in
            try await ImportedWallpaper.adding(scene, to: folder)
        } fail: { [weak self] error in
            Logger.library.error("Can't add the scene \(scene.rawValue, privacy: .public): \(error)")
            self?.problems.append(String(localized: "“\(scene.title)” can’t be added. \(error.localizedDescription)"))
        }]).first
    }

    /// Adds wallpapers that are in the library folder but not in the database. That happens if the app quits
    /// while it adds them, and after the user has removed a damaged database.
    ///
    /// - Returns: Whether there were any.
    @discardableResult
    func recoverWallpapers() async -> Bool {
        let stored = folder.storedWallpapers
        guard stored.count > count, let known = try? context.fetch(FetchDescriptor<Wallpaper>()) else { return false }
        let lost = stored.subtracting(known.map(\.id))
        Logger.library.notice("Found \(lost.count) wallpapers without an entry")
        let recovered = await insert(lost.compactMap { [folder] id in
            guard let (file, added) = folder.storedFile(id) else { return nil }
            return Job(added: added) {
                try await ImportedWallpaper.finding(file, id: id, in: folder)
            } fail: { error in
                Logger.library.error("Can't recover \(file.lastPathComponent, privacy: .private): \(error)")
            }
        })
        return !recovered.isEmpty
    }

    /// Something that ends with a new wallpaper.
    private struct Job {
        let added: Date
        let run: @concurrent @Sendable () async throws -> ImportedWallpaper
        let fail: (any Error) -> Void
    }

    /// Runs the jobs, three at a time, and adds their wallpapers.
    @discardableResult
    private func insert(_ jobs: [Job]) async -> [Wallpaper] {
        guard !jobs.isEmpty else { return [] }
        progress = Progress(done: progress?.done ?? 0, total: (progress?.total ?? 0) + jobs.count)
        var inserted: [Int: Wallpaper] = [:]
        // Every new entry makes the window look at the whole library again. With many files, that is
        // only bearable for a whole group of them.
        var finished: [(index: Int, imported: ImportedWallpaper)] = []
        var lastInsertion = ContinuousClock.now
        func insertFinished() {
            for (index, imported) in finished {
                inserted[index] = insert(Wallpaper(imported, added: jobs[index].added))
            }
            finished = []
            save()
            lastInsertion = .now
        }

        await withTaskGroup(of: (Int, Result<ImportedWallpaper, any Error>).self) { group in
            var waiting = jobs.enumerated().makeIterator()
            func startNext() {
                guard let (index, job) = waiting.next() else { return }
                group.addTask { [run = job.run] in
                    do {
                        return (index, .success(try await run()))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            for _ in 0..<3 { startNext() }

            while let (index, result) = await group.next() {
                switch result {
                case .success(let imported): finished.append((index, imported))
                case .failure(let error): jobs[index].fail(error)
                }
                progress?.done += 1
                startNext()
                if lastInsertion.duration(to: .now) > .seconds(1) { insertFinished() }
            }
        }
        insertFinished()
        if let progress, progress.done >= progress.total { self.progress = nil }
        return inserted.sorted { $0.key < $1.key }.map(\.value)
    }

    /// Adds an entry for a file that is already in the library folder. Call `save()` afterwards.
    @discardableResult
    func insert(_ wallpaper: Wallpaper) -> Wallpaper {
        context.insert(wallpaper)
        count += 1
        return wallpaper
    }

    /// Removes a wallpaper and its files.
    func delete(_ wallpaper: Wallpaper) {
        let id = wallpaper.id, file = file(of: wallpaper), files = FileManager.default
        do {
            if files.fileExists(atPath: file.path(percentEncoded: false)) {
                // Nobody would look for the file of a scene in the Trash. The app can make it again.
                if wallpaper.isScene { try files.removeItem(at: file) } else { try discard(file) }
            }
        } catch {
            problems.append(String(localized: "“\(wallpaper.title)” can’t be deleted. \(error.localizedDescription)"))
            return
        }
        // Unlike `FileManager`, this removes the folder only if it is empty.
        rmdir(folder.wallpaperFolder(of: id).path(percentEncoded: false))
        thumbnails.remove(id)
        context.delete(wallpaper)
        count -= 1
        save()
        didDelete(id)
    }

    func toggleFavorite(_ wallpaper: Wallpaper) {
        wallpaper.isFavorite.toggle()
        save()
    }

    /// Writes changes to the disk. Call it after changing a wallpaper or a playlist.
    func save() {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            Logger.library.error("Can't save: \(error)")
            problems.append(String(localized: "Your changes can’t be saved. \(error.localizedDescription)"))
        }
        didChange()
    }

    func dismissProblems() {
        problems = []
    }

    private func report(_ error: any Error, file: URL) {
        problems.append((error as? VideoFile.Problem)?.localizedDescription
            ?? String(localized: "“\(file.lastPathComponent)” can’t be added. \(error.localizedDescription)"))
    }

    // MARK: - Playlists

    func playlist(_ id: UUID) -> Playlist? {
        var request = FetchDescriptor<Playlist>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// Adds a playlist at the end of the list.
    ///
    /// - Parameter mood: Makes a playlist of all wallpapers with this mood.
    @discardableResult
    func addPlaylist(named name: String, mood: Mood? = nil, wallpapers: [Wallpaper] = []) -> Playlist {
        let last = FetchDescriptor<Playlist>(sortBy: [SortDescriptor(\.position, order: .reverse)])
        let playlist = Playlist(name: name, position: ((try? context.fetch(last))?.first?.position ?? -1) + 1, mood: mood)
        playlist.add(wallpapers)
        context.insert(playlist)
        save()
        return playlist
    }

    /// The wallpapers stay in the library.
    func delete(_ playlist: Playlist) {
        let id = playlist.id
        // While the playlist can still say what is on the desktop.
        didDelete(id)
        context.delete(playlist)
        save()
    }

    /// The wallpapers of a playlist that are in the library, in their order.
    func contents(of playlist: Playlist) -> [(entry: Playlist.Entry, wallpaper: Wallpaper)] {
        if let mood = playlist.mood {
            let request = FetchDescriptor(predicate: Wallpaper.with(mood), sortBy: Self.order)
            // The wallpaper itself stands for its entry, so that it stays the same each time.
            return ((try? context.fetch(request)) ?? []).map { (Playlist.Entry(id: $0.id, wallpaper: $0.id), $0) }
        }
        let entries = playlist.entries, wanted = Set(entries.map(\.wallpaper))
        let request = FetchDescriptor<Wallpaper>(predicate: #Predicate { wanted.contains($0.id) })
        let found = Dictionary(((try? context.fetch(request)) ?? []).map { ($0.id, $0) }) { first, _ in first }
        return entries.compactMap { entry in found[entry.wallpaper].map { (entry, $0) } }
    }

    /// The playlist as the scheduler needs it.
    func plan(of playlist: Playlist) -> PlaylistPlan {
        let rule: PlaylistPlan.Rule = switch playlist.rule {
        case .interval(let minutes): .interval(minutes: minutes, isShuffled: playlist.isShuffled)
        case .timeOfDay: .timeOfDay
        }
        return PlaylistPlan(entries: contents(of: playlist).map { entry, _ in
            PlaylistPlan.Entry(id: entry.id, wallpaper: entry.wallpaper, start: entry.start ?? 0)
        }, rule: rule)
    }

    // MARK: - Storage

    struct StorageUse: Equatable, Sendable {
        let videos: Int
        let cache: Int
    }

    func storageUse() async -> StorageUse {
        async let videos = LibraryFolder.size(of: folder.videos)
        async let cache = LibraryFolder.size(of: folder.cache)
        return await StorageUse(videos: videos, cache: cache)
    }

    /// Deletes everything the app can make again.
    func clearCache() {
        do {
            try thumbnails.removeAll()
        } catch {
            problems.append(String(localized: "The cache can’t be cleared. \(error.localizedDescription)"))
        }
    }
}
