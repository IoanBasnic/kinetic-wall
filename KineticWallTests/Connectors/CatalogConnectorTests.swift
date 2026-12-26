import Foundation
import Testing
@testable import KineticWall

@Suite("Web API")
struct CatalogConnectorTests {
    private static let example = """
        {"wallpapers": [
          {"video": "videos/lake.mp4", "title": "Lake", "creator": "Ada", "about": "A quiet morning", "picture": "lake.jpg", "page": "https://example.com/lake",
           "width": 3840, "height": 2160, "duration": 12.5},
          {"video": "https://cdn.example.org/night_sky.mov"},
          {"video": "file:///etc/passwd", "title": "Not from the web"}
        ], "next": "?page=2"}
        """

    private func connector(
        _ address: String, _ web: PretendWeb, key: String = "", _ change: (inout CatalogSettings) -> Void = { _ in }
    ) -> CatalogConnector {
        var settings = CatalogSettings(address: address)
        change(&settings)
        return CatalogConnector(settings: settings, key: key, web: web.web)
    }

    @Test("Reads the format from the documentation")
    func format() async throws {
        let web = PretendWeb { _ in .text(Self.example) }
        let page = try await connector("https://example.com/api/list.json", web).wallpapers(matching: "", page: nil)
        #expect(page.wallpapers.map(\.title) == ["Lake", "night sky"])
        let lake = try #require(page.wallpapers.first)
        #expect(lake.source.absoluteString == "https://example.com/api/videos/lake.mp4")
        #expect(lake.picture?.absoluteString == "https://example.com/api/lake.jpg")
        #expect(lake.page?.absoluteString == "https://example.com/lake")
        #expect([lake.creator, lake.about] == ["Ada", "A quiet morning"])
        #expect([lake.width, lake.height] == [3840, 2160] && lake.duration == 12.5)
        #expect(page.next == "https://example.com/api/list.json?page=2")
    }

    @Test("Understands a plain list, and loads the next page")
    func plainList() async throws {
        let web = PretendWeb { _ in .text(#"[{"video": "https://example.com/a.mp4"}]"#) }
        let page = try await connector("https://example.com/list", web)
            .wallpapers(matching: "", page: "https://example.com/list?page=2")
        #expect(page.wallpapers.map(\.title) == ["a"])
        #expect(page.next == nil)
        #expect(web.addresses == ["https://example.com/list?page=2"])
    }

    @Test("Lets the server search if it can, and searches itself otherwise")
    func search() async throws {
        let web = PretendWeb { _ in .text(Self.example) }
        let server = connector("https://example.com/find?q={search}&n=20", web)
        #expect(try await server.wallpapers(matching: "night & day", page: nil).wallpapers.count == 2)
        #expect(web.addresses == ["https://example.com/find?q=night%20%26%20day&n=20"])
        let list = connector("https://example.com/list.json", web)
        #expect(try await list.wallpapers(matching: "ada", page: nil).wallpapers.map(\.title) == ["Lake"])
        #expect(try await list.wallpapers(matching: "QUIET", page: nil).wallpapers.map(\.title) == ["Lake"])
    }

    @Test("Sends the token to the server of the catalog, and to nobody else")
    func token() async throws {
        let web = PretendWeb { _ in .text(Self.example) }
        let connector = connector("https://example.com/api/list.json", web, key: "secret")
        let wallpapers = try await connector.wallpapers(matching: "", page: nil).wallpapers
        #expect(web.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        let own = try await connector.files(of: wallpapers[0]), other = try await connector.files(of: wallpapers[1])
        #expect(own.first?.request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(other.first?.request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try await connector.preview(of: wallpapers[0]) == nil, "The player can't send the token.")
        #expect(try await connector.preview(of: wallpapers[1])?.absoluteString == "https://cdn.example.org/night_sky.mov")
        // A catalog could also name another server as its next page.
        _ = try await connector.wallpapers(matching: "", page: "https://evil.example.net/list")
        #expect(web.requests.last?.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try #require(URL(string: "https://example.com:443/x")).isOnServer(of: try #require(URL(string: "https://EXAMPLE.com/"))))
        #expect(!(try #require(URL(string: "http://example.com/x")).isOnServer(of: try #require(URL(string: "https://example.com/")))))
    }

    @Test("Works with an API that has other names, counts its pages and has a header of its own")
    func foreignAPI() async throws {
        let web = PretendWeb { request in
            .text(request.url?.query()?.contains("p=3") == true ? #"{"data": {"results": []}}"# : """
                {"data": {"results": [{"id": 5, "name": "Waves", "author": {"name": "Bo"}, "media": [{"src": "https://cdn.example.org/1.mp4"}, {"src": "/2.mp4"}], "seconds": "8.5"},
                {"name": "No video"}]}}
                """)
        }
        let connector = connector("https://api.example.com/v1/videos?p={page}&q={search}", web, key: "abc") {
            $0.header = "X-Api-Key"
            $0.fields.list = "data.results"
            $0.fields.video = "media.1.src"
            $0.fields.title = "name"
            $0.fields.creator = "author.name"
            $0.fields.about = "id"
            $0.fields.duration = "seconds"
        }
        let page = try await connector.wallpapers(matching: "a", page: nil), waves = try #require(page.wallpapers.first)
        #expect(page.wallpapers.count == 1)
        #expect([waves.title, waves.creator, waves.about, waves.source.absoluteString] == ["Waves", "Bo", "5", "https://api.example.com/2.mp4"])
        #expect(waves.duration == 8.5)
        #expect(page.next == "2")
        #expect(try await connector.wallpapers(matching: "a", page: "3") == RemotePage())
        #expect(web.addresses == ["https://api.example.com/v1/videos?p=1&q=a", "https://api.example.com/v1/videos?p=3&q=a"])
        #expect(web.requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Api-Key") == "abc" && $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test("Puts the key into the address if the API wants that, and nowhere else")
    func keyInAddress() async throws {
        let web = PretendWeb { _ in .text(#"[{"video": "a.mp4"}]"#) }, connector = connector("https://example.com/?key={key}", web, key: "a&b")
        let wallpaper = try #require(try await connector.wallpapers(matching: "", page: nil).wallpapers.first)
        #expect(web.addresses == ["https://example.com/?key=a%26b"])
        #expect(web.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try await connector.preview(of: wallpaper)?.absoluteString == "https://example.com/a.mp4")
    }

    @Test("Says which field has no videos")
    func wrongField() async {
        let web = PretendWeb { _ in .text(#"{"wallpapers": [{"url": "https://example.com/a.mp4"}, {"url": "https://example.com/b.mp4"}]}"#) }
        await #expect(throws: CatalogConnector.Problem.noVideos(field: "video")) {
            try await connector("https://example.com", web).wallpapers(matching: "", page: nil)
        }
    }

    @Test("Survives strange values")
    func strangeValues() throws {
        let url = try #require(URL(string: "https://example.com"))
        let page = try CatalogConnector.read(Data(#"[{"video": "a.mp4", "title": null, "width": 1e300, "height": -5, "duration": [], "picture": 7, "page": "javascript:alert(1)"}, 3, null]"#.utf8), from: url)
        let wallpaper = try #require(page.wallpapers.first)
        #expect(page.wallpapers.count == 1)
        #expect([wallpaper.width, wallpaper.height] == [0, 0] && wallpaper.duration == 0 && wallpaper.page == nil && wallpaper.title == "a")
    }

    @Test("Says what is wrong")
    func problems() async {
        func answer(_ answer: PretendWeb.Answer) -> CatalogConnector {
            connector("https://example.com", PretendWeb { _ in answer })
        }
        await #expect(throws: WebProblem.accessDenied) { try await answer(.text("", status: 401)).wallpapers(matching: "", page: nil) }
        await #expect(throws: WebProblem.notUnderstood) { try await answer(.text("<html>")).wallpapers(matching: "", page: nil) }
        await #expect(throws: WebProblem.notUnderstood) { try await answer(.text(#"{"films": []}"#)).wallpapers(matching: "", page: nil) }
        for address in ["", "example", "ftp://example.com", "file:///etc/hosts"] {
            await #expect(throws: WebProblem.hostNotFound(address)) {
                try await connector(address, PretendWeb { _ in .text("[]") }).wallpapers(matching: "", page: nil)
            }
        }
    }
}
