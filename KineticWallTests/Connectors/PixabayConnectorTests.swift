import Foundation
import Synchronization
import Testing
@testable import KineticWall

@Suite("Pixabay")
struct PixabayConnectorTests {
    /// Shaped like the example in Pixabay's documentation.
    private static let answer = """
        {"total": 200, "totalHits": 60, "hits": [
          {"id": 125, "pageURL": "https://pixabay.com/videos/id-125/", "type": "film", "tags": "flowers, yellow, blossom, spring", "duration": 12,
           "videos": {
             "large": {"url": "", "width": 0, "height": 0, "size": 0, "thumbnail": ""},
             "medium": {"url": "https://cdn.pixabay.com/video/125_medium.mp4", "width": 1920, "height": 1080, "size": 3562083, "thumbnail": "https://cdn.pixabay.com/video/125_medium.jpg"},
             "small": {"url": "https://cdn.pixabay.com/video/125_small.mp4", "width": 1280, "height": 720, "size": 1030736, "thumbnail": "https://cdn.pixabay.com/video/125_small.jpg"},
             "tiny": {"url": "https://cdn.pixabay.com/video/125_tiny.mp4", "width": 640, "height": 360, "size": 426799, "thumbnail": "https://cdn.pixabay.com/video/125_tiny.jpg"}},
           "views": 4462, "user_id": 1281706, "user": "Coverr-Free-Footage"}
        ]}
        """

    private func connector(_ web: PretendWeb, now: @escaping @Sendable () -> Date = { .now }) -> PixabayConnector {
        let folder = FileManager.default.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        return PixabayConnector(key: "MY-KEY", web: web.web, answers: StoredAnswers(folder: folder, now: now))
    }

    @Test("Finds videos and says where they come from")
    func finding() async throws {
        let web = PretendWeb { _ in .text(Self.answer) }, connector = connector(web)
        defer { connector.answers.removeAll() }
        let page = try await connector.wallpapers(matching: "yellow flowers", page: nil), flowers = try #require(page.wallpapers.first)
        #expect(flowers.title == "Flowers, Yellow, Blossom")
        #expect(flowers.creator == "Coverr-Free-Footage")
        #expect(flowers.page?.absoluteString == "https://pixabay.com/videos/id-125/")
        #expect(flowers.picture?.lastPathComponent == "125_small.jpg")
        #expect([flowers.width, flowers.height] == [1920, 1080] && flowers.duration == 12)
        #expect(page.next == "2")
        #expect(try await connector.wallpapers(matching: "yellow flowers", page: "2").next == nil)
        let address = try #require(web.addresses.first)
        #expect(address.contains("q=yellow%20flowers") && address.contains("safesearch=true") && address.hasSuffix("key=MY-KEY"))
        #expect(try await connector.files(of: flowers).map(\.name) == ["1920 × 1080", "1280 × 720", "640 × 360"])
        #expect(try await connector.preview(of: flowers)?.lastPathComponent == "125_tiny.mp4")
    }

    @Test("Asks the same question only once a day, and never writes down the key")
    func storedAnswers() async throws {
        let web = PretendWeb { _ in .text(Self.answer) }, later = Mutex(TimeInterval(0)), connector = connector(web) { .now + later.withLock { $0 } }
        defer { connector.answers.removeAll() }
        for _ in 0..<3 { _ = try await connector.wallpapers(matching: "sea", page: nil) }
        #expect(web.requests.count == 1)
        for name in try FileManager.default.contentsOfDirectory(atPath: connector.answers.folder.path()) {
            let text = try String(contentsOf: connector.answers.folder.appending(path: name), encoding: .utf8)
            #expect(!name.contains("MY-KEY") && !text.contains("MY-KEY"))
        }
        later.withLock { $0 = 25 * 60 * 60 }
        _ = try await connector.wallpapers(matching: "sea", page: nil)
        #expect(web.requests.count == 2)
    }

    @Test("Says when the key is wrong, and doesn't remember that")
    func wrongKey() async throws {
        let isWrong = Mutex(true)
        let connector = connector(PretendWeb { _ in
            isWrong.withLock { $0 } ? .text("[ERROR 400] Invalid or missing API key", status: 400) : .text(Self.answer)
        })
        defer { connector.answers.removeAll() }
        await #expect(throws: PixabayConnector.Problem.wrongKey) { try await connector.wallpapers(matching: "", page: nil) }
        isWrong.withLock { $0 = false }
        #expect(try await connector.wallpapers(matching: "", page: nil).wallpapers.count == 1)
    }
}
