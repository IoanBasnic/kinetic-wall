import AppKit
import Foundation
import Synchronization
import Testing
@testable import KineticWall

@MainActor
@Suite("Looking around in a connector", .timeLimit(.minutes(1)))
struct BrowserTests {
    private let connection = Connection(name: "API", service: .catalog(CatalogSettings(address: "https://example.com/?q={search}&p={page}")))

    private func browser(_ web: PretendWeb) -> Browser {
        let service = connection.service
        return Browser(connection: connection) { service.connector(key: "", web: web.web) }
    }

    @Test("Loads page after page, and shows nothing twice")
    func paging() async throws {
        let web = PretendWeb { request in
            let page = Int(request.url?.absoluteString.last.map(String.init) ?? "") ?? 0
            // Each page repeats the last entry of the one before.
            return .text(page > 3 ? "[]" : #"[{"video": "\#(page - 1).mp4"}, {"video": "\#(page).mp4"}]"#)
        }
        let browser = browser(web)
        #expect(!browser.hasBegun && web.requests.isEmpty)
        browser.begin()
        browser.begin()
        try await eventually("First page") { !browser.isLoading }
        #expect(browser.wallpapers.map(\.title) == ["0", "1"] && browser.hasMore && web.requests.count == 1)
        for _ in 0..<5 {
            browser.loadMore()
            browser.loadMore()
            try await eventually("Next page") { !browser.isLoading }
        }
        #expect(browser.wallpapers.map(\.title) == ["0", "1", "2", "3"] && !browser.hasMore)
        #expect(web.requests.count == 4)
    }

    @Test("Waits until the user has stopped typing")
    func searching() async throws {
        let web = PretendWeb { request in .text(#"[{"video": "https://example.com/\#(request.url?.query() ?? "").mp4"}]"#) }, browser = browser(web)
        for text in ["s", "se", "sea "] { browser.text = text }
        #expect(browser.isLoading)
        try await eventually("Results") { !browser.isLoading }
        #expect(web.addresses == ["https://example.com/?q=sea&p=1"])
        #expect(browser.wallpapers.count == 1)
        // Return doesn't wait, and ends the search that would come later.
        browser.text = "hill"
        browser.search()
        try await eventually("Results") { !browser.isLoading }
        try await Task.sleep(for: .milliseconds(700))
        #expect(web.addresses.last == "https://example.com/?q=hill&p=1" && web.requests.count == 2)
    }

    @Test("Says what went wrong, and tries again")
    func problems() async throws {
        let isOffline = Mutex(true)
        let browser = browser(PretendWeb { _ in
            if isOffline.withLock({ $0 }) { throw WebProblem.offline }
            return .text(#"[{"video": "a.mp4"}]"#)
        })
        browser.begin()
        try await eventually("Problem") { !browser.isLoading }
        #expect(browser.problem == WebProblem.offline.errorDescription && browser.wallpapers.isEmpty)
        isOffline.withLock { $0 = false }
        browser.retry()
        try await eventually("Results") { !browser.isLoading }
        #expect(browser.problem == nil && browser.wallpapers.count == 1)
        // What was found stays when the next page can't be loaded.
        isOffline.withLock { $0 = true }
        browser.loadMore()
        try await eventually("Problem") { !browser.isLoading }
        #expect(browser.problem != nil && browser.wallpapers.count == 1 && browser.hasMore)
    }

    @Test("Loads small pictures, with the key if the server wants it")
    func pictures() async throws {
        let image = NSImage(size: CGSize(width: 2000, height: 1000), flipped: false) { rect in NSColor.red.setFill(); rect.fill(); return true }
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init)), jpeg = try #require(bitmap.representation(using: .jpeg, properties: [:]))
        let web = PretendWeb { _ in PretendWeb.Answer(body: jpeg) }
        let connector = CatalogConnector(settings: CatalogSettings(address: "https://example.com"), key: "k", web: web.web)
        let pictures = RemotePictures { connector }, address = try #require(URL(string: "https://example.com/a.jpg"))
        let wallpaper = RemoteWallpaper(id: "a", source: address, title: "A", picture: address)
        #expect(pictures.imageInMemory(of: wallpaper) == nil)
        let picture = try #require(await pictures.image(of: wallpaper))
        #expect(picture.width == 640 && picture.height == 320)
        #expect(pictures.imageInMemory(of: wallpaper) != nil)
        _ = await pictures.image(of: wallpaper)
        #expect(web.requests.count == 1 && web.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        #expect(RemotePictures.small(Data("no picture".utf8)) == nil)

        // With room for not a single one, it still doesn't have to be loaded twice.
        let crowded = RemotePictures(limit: 1) { connector }
        for _ in 0..<3 { #expect(await crowded.image(of: wallpaper)?.width == 640) }
        #expect(web.requests.count == 2 && crowded.imageInMemory(of: wallpaper) == nil)

        // Nor if several tiles want it at the same time.
        let asked = RemotePictures { connector }
        asked.prepare([wallpaper])
        async let one = asked.image(of: wallpaper)
        async let two = asked.image(of: wallpaper)
        let both = await [one, two]
        #expect(both.allSatisfy { $0 != nil })
        #expect(web.requests.count == 3)
    }

    @Test("Prepares pictures before they are needed, but only real ones")
    func preparing() async throws {
        let web = PretendWeb { _ in .text("no picture") }, connector = CatalogConnector(settings: CatalogSettings(address: "https://example.com"), web: web.web)
        let pictures = RemotePictures { connector }, address = try #require(URL(string: "https://example.com/a"))
        let all = (0..<6).map { RemoteWallpaper(id: "\($0)", source: address, title: "", picture: $0 < 3 ? address.appending(path: "\($0).jpg") : nil) }
        pictures.prepare(all)
        try await eventually("Pictures") { web.requests.count == 3 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(web.requests.map { $0.url?.lastPathComponent } == ["0.jpg", "1.jpg", "2.jpg"])
    }

    @Test("Takes the first picture of a video that has no other")
    func firstFrame() async throws {
        let clip = try await Clips.url(for: Clips.small)
        defer { try? FileManager.default.removeItem(at: clip) }
        struct Films: Connector {
            let film: URL
            var web = Web()
            func wallpapers(matching text: String, page: String?) async throws -> RemotePage { RemotePage() }
            func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile] { [] }
            func preview(of wallpaper: RemoteWallpaper) async throws -> URL? { film }
        }
        let picture = await RemotePictures { Films(film: clip) }.image(of: RemoteWallpaper(id: "a", source: clip, title: "A"))
        #expect(picture?.width == 640 && picture?.height == 360)
    }
}
