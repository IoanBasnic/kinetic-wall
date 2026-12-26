import Foundation
import Testing
@testable import KineticWall

@Suite("NASA")
struct NASAConnectorTests {
    /// Shortened from a real answer of 2026-12-26.
    private static let search = """
        {"collection": {"version": "1.1", "href": "http://images-api.nasa.gov/search?q=earth", "items": [
          {"href": "https://images-assets.nasa.gov/video/Earth in 4K/collection.json",
           "data": [{"center": "JSC", "date_created": "2022-08-05T00:00:00Z", "description": "The people who get to see the Earth from space.",
             "media_type": "video", "nasa_id": "Earth in 4K", "title": "Earth from Space in 4K"}],
           "links": [
             {"href": "https://images-assets.nasa.gov/video/Earth in 4K/Earth in 4K~large.jpg", "rel": "alternate", "render": "image", "width": 800, "height": 421},
             {"href": "https://images-assets.nasa.gov/video/Earth in 4K/Earth in 4K~medium.jpg", "rel": "alternate", "render": "image", "width": 400},
             {"href": "https://images-assets.nasa.gov/video/Earth in 4K/Earth in 4K~thumb.jpg", "rel": "preview", "render": "image", "width": 300},
             {"href": "https://images-assets.nasa.gov/video/Earth in 4K/Earth in 4K.srt", "rel": "captions"}]},
          {"href": "https://images-assets.nasa.gov/video/old/collection.json", "data": [{"nasa_id": "old", "photographer": "Ann Lee"}]}
        ], "metadata": {"total_hits": 359}, "links": [{"rel": "next", "prompt": "Next", "href": "http://images-api.nasa.gov/search?q=earth&page=2"}]}}
        """
    private static let asset = """
        {"collection": {"items": [\(["~orig.mp4", ".srt", "~large_thumb_00001.jpg", "~mobile.mp4", "~preview.mp4", "~small.mp4", "~large.mp4", "~medium.mp4"]
            .map { #"{"href": "http://images-assets.nasa.gov/video/Earth in 4K/Earth in 4K\#($0)"}"# }.joined(separator: ","))]}}
        """

    private static let web = PretendWeb { request in
        if request.httpMethod == "HEAD" {
            return request.url?.absoluteString.contains("~small") == true ? .text("", status: 500) : .text("", headers: ["Content-Length": "5000"])
        }
        return .text(request.url?.path().hasPrefix("/asset/") == true ? asset : search)
    }

    @Test("Finds videos, with a picture that is large enough")
    func finding() async throws {
        let page = try await NASAConnector(web: Self.web.web).wallpapers(matching: "earth & moon", page: "3")
        #expect(Self.web.addresses.contains("https://images-api.nasa.gov/search?q=earth%20%26%20moon&media_type=video&page_size=48&page=3"))
        #expect(page.next == "4")
        #expect(page.wallpapers.map(\.title) == ["Earth from Space in 4K", "old"])
        #expect(page.wallpapers.map(\.creator) == ["NASA", "NASA/Ann Lee"])
        let earth = try #require(page.wallpapers.first)
        #expect(earth.picture?.absoluteString == "https://images-assets.nasa.gov/video/Earth%20in%204K/Earth%20in%204K~large.jpg")
        #expect(earth.page?.absoluteString == "https://images.nasa.gov/details/Earth%20in%204K")
        #expect(earth.source == earth.page)
    }

    @Test("Offers the versions from the best to the smallest, always over a secure connection")
    func files() async throws {
        let connector = NASAConnector(web: Self.web.web)
        let earth = try #require(try await connector.wallpapers(matching: "", page: nil).wallpapers.first)
        let files = try await connector.files(of: earth)
        #expect(files.map(\.request.url?.lastPathComponent) == ["orig", "large", "medium", "small"].map { "Earth in 4K~\($0).mp4" })
        #expect(files.map(\.size) == [5000, 5000, 5000, nil], "Not knowing a size is no reason to hide a version.")
        #expect(files.allSatisfy { $0.request.url?.scheme == "https" && $0.fileName == "Earth from Space in 4K.mp4" })
        #expect(try await connector.preview(of: earth)?.lastPathComponent == "Earth in 4K~mobile.mp4")
    }

    @Test("Says when NASA has a problem")
    func problems() async {
        await #expect(throws: WebProblem.status(502)) {
            try await NASAConnector(web: PretendWeb { _ in .text("Bad gateway", status: 502) }.web).wallpapers(matching: "", page: nil)
        }
        await #expect(throws: WebProblem.notUnderstood) {
            try await NASAConnector(web: PretendWeb { _ in .text("{}") }.web).wallpapers(matching: "", page: nil)
        }
    }

    @Test("Suggests the best version that isn't unreasonably large")
    func suggestion() throws {
        let request = URLRequest(url: try #require(URL(string: "https://example.com")))
        func files(_ sizes: Int64?...) -> [RemoteFile] { sizes.map { RemoteFile(name: "\($0 ?? 0)", request: request, fileName: "", size: $0) } }
        #expect(RemoteFile.suggestion(among: files(900_000_000, 200_000_000, 50_000_000))?.size == 200_000_000)
        #expect(RemoteFile.suggestion(among: files(900_000_000, 800_000_000))?.size == 800_000_000)
        #expect(RemoteFile.suggestion(among: files(nil, 5))?.name == "0")
        #expect(RemoteFile.suggestion(among: []) == nil)
        #expect(RemoteFile.fileName(for: "Day/Night: 1", ending: "MOV") == "Day Night  1.mov")
        #expect(RemoteFile.fileName(for: " ", ending: "") == "Wallpaper.mp4")
        #expect(RemoteFile.fileName(for: "..hidden\n\u{0}", ending: "mp4") == "hidden.mp4")
        #expect(RemoteFile.fileName(for: "../../etc/passwd", ending: "mp4") == "etc passwd.mp4")
        let long = RemoteFile.fileName(for: String(repeating: "👨‍👩‍👧‍👦", count: 90), ending: "mp4")
        #expect(long.utf8.count <= 255 && long.hasPrefix("👨‍👩‍👧‍👦") && long.hasSuffix("👨‍👩‍👧‍👦.mp4"), "Never half an emoji")
    }
}
