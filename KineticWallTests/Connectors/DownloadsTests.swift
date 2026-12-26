import Foundation
import Synchronization
import Testing
@testable import KineticWall

@MainActor
@Suite("Downloads", .timeLimit(.minutes(1)))
struct DownloadsTests {
    private let temporary: TemporaryLibrary
    private let connection = Connection(name: "My films", service: .catalog(CatalogSettings(address: "https://example.com/list")))

    init() throws { temporary = try TemporaryLibrary() }

    private func downloads(_ web: Web) -> Downloads {
        let connections = Connections(defaults: TemporaryDefaults(), keychain: PretendKeychain().keychain, web: web)
        return Downloads(library: temporary.library, connections: connections, pauses: [.milliseconds(1), .milliseconds(1)])
    }

    private func remote(_ name: String) throws -> RemoteWallpaper {
        let source = try #require(URL(string: "https://example.com/\(name).mov"))
        return RemoteWallpaper(
            id: name, source: source, title: "The \(name)", creator: "Ada",
            page: URL(string: "https://example.com/about/\(name)"), style: .space
        )
    }

    private var storedFiles: [String] { get throws { try temporary.contents(of: temporary.folder.videos).filter { $0.contains("/") } } }

    @Test("Brings a video into the library, and remembers where it is from")
    func bringing() async throws {
        let clip = try Data(contentsOf: try await temporary.clip("clip.mov")), web = PretendWeb { _ in PretendWeb.Answer(body: clip) }
        let downloads = downloads(web.web), lake = try remote("lake")
        var arrived: [String] = []
        downloads.start(lake, from: connection) { arrived.append($0.title) }
        downloads.start(lake, from: connection) { arrived.append("again: " + $0.title) }
        #expect(downloads.all.count == 1 && downloads[lake] != nil)
        try await eventually("Wallpaper") { downloads.all.isEmpty }
        #expect(arrived == ["The lake", "again: The lake"])
        #expect(web.requests.count == 1)

        let wallpaper = try temporary.wallpaper("The lake")
        #expect(wallpaper.creator == "Ada" && wallpaper.style == .space && wallpaper.width == 320 && wallpaper.duration == 0.5)
        #expect(wallpaper.origin == WallpaperOrigin(source: lake.source, name: "My films", page: lake.page))
        #expect(try storedFiles == ["\(wallpaper.id.uuidString)/The lake.mov"])
        #expect(try Data(contentsOf: temporary.library.file(of: wallpaper)) == clip)

        // It is there now, so nothing has to be loaded a second time.
        try temporary.restart()
        let later = self.downloads(web.web)
        later.start(lake, from: connection) { arrived.append($0.title) }
        #expect(arrived.last == "The lake" && later.all.isEmpty && web.requests.count == 1)
        #expect(temporary.library.wallpaper(from: try remote("sea").source) == nil)
    }

    @Test("Goes on by itself after a lost connection")
    func interruptions() async throws {
        let clip = try await temporary.clip("clip.mov"), rests = Mutex<[Data?]>([])
        let downloads = downloads(Web(load: { _ in throw WebProblem.notFound }, download: { _, rest, _ in
            let count = rests.withLock { $0.append(rest); return $0.count }
            if count < 3 { throw WebProblem.interrupted(Data([UInt8(count)])) }
            let copy = clip.deletingLastPathComponent().appending(path: "copy.mov")
            try FileManager.default.copyItem(at: clip, to: copy)
            return copy
        }))
        downloads.start(try remote("lake"), from: connection)
        try await eventually("Wallpaper") { downloads.all.isEmpty }
        #expect(rests.withLock { $0 } == [nil, Data([1]), Data([2])], "Each attempt begins where the last one ended.")
        #expect(temporary.titles == ["The lake"])
    }

    @Test("Says why it failed, and can be tried again")
    func failing() async throws {
        let clip = try Data(contentsOf: try await temporary.clip("clip.mov")), answer = Mutex(PretendWeb.Answer(status: 404))
        let downloads = downloads(PretendWeb { _ in answer.withLock { $0 } }.web), lake = try remote("lake")
        downloads.start(lake, from: connection)
        try await eventually("Problem") { downloads[lake]?.problem != nil }
        #expect(downloads[lake]?.problem == WebProblem.notFound.errorDescription)
        #expect(downloads[lake]?.progress == nil && !downloads.isBusy, "A failed one doesn't keep the app from quitting")

        answer.withLock { $0 = .text("This is no video.") }
        downloads.retry(try #require(downloads[lake]))
        #expect(downloads[lake]?.problem == nil)
        try await eventually("Problem") { downloads[lake]?.problem != nil }
        #expect(downloads[lake]?.problem?.contains("can’t be played") == true)
        #expect(try storedFiles.isEmpty && temporary.library.count == 0 && temporary.library.progress == nil && temporary.library.problems.isEmpty)

        answer.withLock { $0 = PretendWeb.Answer(body: clip) }
        // Clicking the button of the wallpaper again does the same.
        downloads.start(lake, from: connection)
        try await eventually("Wallpaper") { downloads.all.isEmpty }
        #expect(temporary.titles == ["The lake"])
    }

    @Test("Loads two at a time, in the order of the clicks, and can be cancelled")
    func queue() async throws {
        let clip = try Data(contentsOf: try await temporary.clip("clip.mov")), begun = Mutex<[String]>([]), mayEnd = Mutex<Set<String>>([])
        let downloads = downloads(Web(load: { _ in throw WebProblem.notFound }, download: { request, _, progress in
            let name = request.url?.deletingPathExtension().lastPathComponent ?? ""
            begun.withLock { $0.append(name) }
            progress(1, 4)
            while !mayEnd.withLock({ $0.contains(name) }) { try await Task.sleep(for: .milliseconds(2)) }
            let file = FileManager.default.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString).mov")
            try clip.write(to: file)
            return file
        }))
        let all = try ["a", "b", "c", "d"].map(remote)
        for wallpaper in all { downloads.start(wallpaper, from: connection) }
        try await eventually("Progress") { downloads[all[0]]?.progress == 0.25 && downloads[all[1]]?.progress == 0.25 }
        #expect(begun.withLock { Set($0) } == ["a", "b"] && downloads.isBusy)
        #expect(downloads[all[2]]?.state == .waiting && downloads[all[3]]?.state == .waiting)

        downloads.cancel(try #require(downloads[all[2]]))
        downloads.cancel(try #require(downloads[all[0]]))
        try await eventually("The next one") { begun.withLock { $0.contains("d") } }
        mayEnd.withLock { $0 = ["a", "b", "c", "d"] }
        try await eventually("The end") { downloads.all.isEmpty }
        #expect(Set(temporary.titles) == ["The b", "The d"])
        #expect(!begun.withLock { $0.contains("c") })
    }

    @Test("Doesn't begin what will not fit")
    func space() async throws {
        let settings = S3Settings(bucket: "films"), web = PretendWeb { _ in .text("") }
        let lake = RemoteWallpaper(id: "lake.mov", source: try remote("lake").source, title: "Lake", size: 900_000_000_000_000)
        let downloads = downloads(web.web)
        downloads.start(lake, from: Connection(name: "S3", service: .s3(settings)))
        try await eventually("Problem") { downloads[lake]?.problem != nil }
        #expect(downloads[lake]?.problem == Downloads.Problem.noSpace(needed: 900_000_000_000_000).errorDescription)
        #expect(web.requests.isEmpty)
        downloads.cancel(try #require(downloads[lake]))
        #expect(downloads.all.isEmpty)
    }
}
