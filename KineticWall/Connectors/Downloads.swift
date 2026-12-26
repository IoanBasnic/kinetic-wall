import Foundation
import Observation
import OSLog
import Synchronization

/// One wallpaper on its way into the library.
@Observable
final class Download: Identifiable {
    enum State: Equatable {
        case waiting
        /// In bytes. The total is nil if the server doesn't say it.
        case loading(done: Int64, total: Int64?)
        case adding
        case failed(String)
    }

    let wallpaper: RemoteWallpaper
    let connection: Connection
    fileprivate(set) var state = State.waiting

    /// The name of the version that the user chose. Nil for the suggested one.
    @ObservationIgnored fileprivate var version: String?
    /// Continues an interrupted download.
    @ObservationIgnored fileprivate var rest: Data?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    /// What to do with the wallpaper when it is there.
    @ObservationIgnored fileprivate var then: [(Wallpaper) -> Void] = []

    fileprivate init(_ wallpaper: RemoteWallpaper, version: String?, from connection: Connection) {
        self.wallpaper = wallpaper
        self.version = version
        self.connection = connection
    }

    var id: URL { wallpaper.source }

    /// Why it failed.
    var problem: String? { if case .failed(let problem) = state { problem } else { nil } }

    /// From 0 to 1. Nil if nobody knows.
    var progress: Double? {
        switch state {
        case .waiting: 0
        case .loading(let done, let total): total.map { min(1, Double(done) / Double(max($0, 1))) }
        case .adding: 1
        case .failed: nil
        }
    }
}

/// Brings wallpapers from connectors into the library. Goes on when the main window is closed.
@Observable
final class Downloads {
    /// In the order in which they were started.
    private(set) var all: [Download] = []
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let connections: Connections
    /// How long to wait before an interrupted download goes on, for each attempt.
    @ObservationIgnored private let pauses: [Duration]
    /// More at the same time would only make each of them slower.
    private static let mostAtOnce = 2

    init(library: Library, connections: Connections, pauses: [Duration] = [.seconds(1), .seconds(4), .seconds(15), .seconds(30)]) {
        self.library = library
        self.connections = connections
        self.pauses = pauses
    }

    /// Whether something is still on its way.
    var isBusy: Bool { all.contains { $0.problem == nil } }

    /// The download of a wallpaper, also if it has failed.
    subscript(wallpaper: RemoteWallpaper) -> Download? { all.first { $0.id == wallpaper.source } }

    /// Downloads a wallpaper, unless it is in the library or on its way already.
    ///
    /// - Parameters:
    ///   - version: The name of one of its files. Without it, a good one that is not unreasonably large.
    ///   - then: Called with the wallpaper when it is in the library.
    func start(_ wallpaper: RemoteWallpaper, version: String? = nil, from connection: Connection, then: @escaping (Wallpaper) -> Void = { _ in }) {
        if let existing = library.wallpaper(from: wallpaper.source) { return then(existing) }
        if let download = self[wallpaper] {
            download.then.append(then)
            if download.problem != nil {
                download.version = version ?? download.version
                retry(download)
            }
            return
        }
        let download = Download(wallpaper, version: version, from: connection)
        download.then = [then]
        all.append(download)
        startNext()
    }

    /// Goes on with a download that has failed.
    func retry(_ download: Download) {
        guard download.problem != nil else { return }
        download.state = .waiting
        startNext()
    }

    /// Ends a download, or takes a failed one off the list.
    func cancel(_ download: Download) {
        download.task?.cancel()
        all.removeAll { $0 === download }
        startNext()
    }

    private func startNext() {
        while all.count(where: { $0.task != nil }) < Self.mostAtOnce, let next = all.first(where: { $0.task == nil && $0.state == .waiting }) {
            next.state = .loading(done: 0, total: nil)
            next.task = Task { await run(next) }
        }
    }

    private func run(_ download: Download) async {
        do {
            let wallpaper = try await bring(download)
            all.removeAll { $0 === download }
            download.then.forEach { $0(wallpaper) }
        } catch {
            if Task.isCancelled || error is CancellationError {
                all.removeAll { $0 === download }
            } else {
                Logger.connectors.error("Can't download \(download.wallpaper.title, privacy: .private): \(error)")
                download.state = .failed(error.localizedDescription)
            }
        }
        download.task = nil
        startNext()
    }

    private func bring(_ download: Download) async throws -> Wallpaper {
        // Asked again each time, because addresses can work for a while only.
        let files = try await connections.connector(for: download.connection).files(of: download.wallpaper)
        guard let file = files.first(where: { $0.name == download.version }) ?? RemoteFile.suggestion(among: files) else { throw WebProblem.notFound }
        try await Self.checkSpace(for: file.size ?? 0, in: library.videosFolder)

        let loaded = try await load(file, download)
        // Still there if it can't be added.
        defer { try? FileManager.default.removeItem(at: loaded) }
        try Task.checkCancellation()
        download.state = .adding
        let origin = WallpaperOrigin(source: download.wallpaper.source, name: download.connection.name, page: download.wallpaper.page)
        return try await library.add(download: loaded, named: file.fileName, as: download.wallpaper, from: origin)
    }

    private func load(_ file: RemoteFile, _ download: Download) async throws -> URL {
        let latest = Mutex(ContinuousClock.Instant?.none)
        let report: @Sendable (Int64, Int64?) -> Void = { [weak download] done, total in
            // Hundreds of times a second would only keep the window busy.
            let isDue = latest.withLock { latest in
                if done != total, let last = latest, last.duration(to: .now) < .milliseconds(100) { return false }
                latest = .now
                return true
            }
            guard isDue else { return }
            Task { @MainActor in
                if let download, case .loading = download.state { download.state = .loading(done: done, total: total ?? file.size) }
            }
        }
        for pause in pauses {
            do {
                return try await connections.web.download(file.request, download.rest, report)
            } catch WebProblem.interrupted(let rest) {
                download.rest = rest
                try await Task.sleep(for: pause)
            }
        }
        do {
            return try await connections.web.download(file.request, download.rest, report)
        } catch WebProblem.interrupted(let rest) {
            // For when the user tries it again.
            download.rest = rest
            throw WebProblem.interrupted(nil)
        }
    }

    enum Problem: LocalizedError, Equatable {
        case noSpace(needed: Int64)

        var errorDescription: String? {
            switch self {
            case .noSpace(let needed): String(localized: "There isn’t enough space on your Mac. The video needs \(needed.formatted(.byteCount(style: .file))).")
            }
        }
    }

    /// Asking macOS for the free space can take a moment.
    @concurrent
    private static func checkSpace(for size: Int64, in folder: URL) async throws {
        /// macOS itself needs some room to breathe.
        let reserve: Int64 = 1_000_000_000
        let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        if let free, size > 0, free < size + reserve { throw Problem.noSpace(needed: size) }
    }
}
