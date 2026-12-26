import Foundation
import Synchronization
import Testing
@testable import KineticWall

/// Real requests to a server on this Mac.
@Suite("Network requests", .timeLimit(.minutes(1)))
struct WebTests {
    private let web = Web()
    private static let film = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 5) })

    @Test("Loads an answer and leaves no traces")
    func loading() async throws {
        let server = try await LocalServer { request in
            .init(headers: ["Set-Cookie": "who=me; Path=/", "Cache-Control": "max-age=1000"], body: Data("Hello \(request.path)".utf8))
        }
        for _ in 0..<2 {
            let (data, response) = try await web.load(URLRequest(url: try server.url("/a?b=c")))
            #expect(String(decoding: data, as: UTF8.self) == "Hello /a?b=c")
            #expect(response.isSuccess)
        }
        #expect(server.requests.count == 2, "Nothing is kept on the disk.")
        #expect(server.requests.allSatisfy { $0.headers["cookie"] == nil && $0.headers["user-agent"] == "KineticWall" })
    }

    @Test("Downloads a file and says how far it is")
    func downloading() async throws {
        let server = try await LocalServer { _ in .init(body: Self.film) }, steps = Mutex<[(Int64, Int64?)]>([])
        let file = try await web.download(URLRequest(url: try server.url("/film.mp4")), nil) { done, total in steps.withLock { $0.append((done, total)) } }
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try Data(contentsOf: file) == Self.film)
        let all = steps.withLock { $0 }
        #expect(all.last?.0 == 3_000_000 && all.last?.1 == 3_000_000)
        #expect(all.map(\.0) == all.map(\.0).sorted())
    }

    @Test("Goes on where an interrupted download ended")
    func resuming() async throws {
        let server = try await LocalServer { request in
            var headers = ["ETag": "\"film-1\"", "Accept-Ranges": "bytes", "Last-Modified": "Thu, 24 Dec 2026 10:00:00 GMT"]
            guard let start = request.headers["range"].flatMap({ Int($0.replacing("bytes=", with: "").replacing("-", with: "")) }) else {
                return .init(headers: headers, body: Self.film, breaksAfter: 2_000_000)
            }
            headers["Content-Range"] = "bytes \(start)-\(Self.film.count - 1)/\(Self.film.count)"
            return .init(status: 206, headers: headers, body: Self.film.dropFirst(start))
        }
        let request = URLRequest(url: try server.url("/film.mp4"))
        var rest: Data?
        do {
            _ = try await web.download(request, nil) { _, _ in }
            Issue.record("The connection was cut, so this can't have worked.")
        } catch WebProblem.interrupted(let data) {
            rest = data
        }
        #expect(rest != nil)
        let file = try await web.download(request, rest) { _, _ in }
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try Data(contentsOf: file) == Self.film)
        let start = try #require(server.requests.last?.headers["range"])
        #expect(start != "bytes=0-", "Only the rest is loaded again.")
    }

    @Test("Can be cancelled at any time")
    func cancelling() async throws {
        let server = try await LocalServer { _ in .init(headers: ["Content-Length": "3000000"], body: Self.film.prefix(100_000), hangs: true) }
        let request = URLRequest(url: try server.url("/film.mp4")), hasBegun = AsyncStream<Void>.makeStream()
        let download = Task { [web] in try await web.download(request, nil) { _, _ in hasBegun.continuation.yield() } }
        for await _ in hasBegun.stream { break }
        download.cancel()
        await #expect(throws: CancellationError.self) { try await download.value }
        let loading = Task { [web] in try await web.load(request) }
        loading.cancel()
        await #expect(throws: CancellationError.self) { try await loading.value }
    }

    @Test("Doesn't take the key along to another server")
    func redirects() async throws {
        let other = try await LocalServer { _ in .init(body: Data("other".utf8)) }, target = try other.url("/there").absoluteString
        let server = try await LocalServer { request in
            switch request.path {
            case "/away": .init(status: 302, headers: ["Location": target])
            case "/near": .init(status: 302, headers: ["Location": "/end"])
            default: .init(body: Data("own".utf8))
            }
        }
        for path in ["/away", "/near"] {
            var request = URLRequest(url: try server.url(path))
            request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
            request.setValue("secret", forHTTPHeaderField: "X-Api-Key")
            _ = try await web.load(request)
        }
        #expect(server.requests.first?.headers["authorization"] == "Bearer secret")
        #expect(other.requests.count == 1)
        #expect(other.requests.first?.headers["authorization"] == nil)
        #expect(other.requests.first?.headers["x-api-key"] == nil)
        #expect(server.requests.last?.path == "/end")
        #expect(server.requests.last?.headers["authorization"] == "Bearer secret", "It is the same server.")
        let secure = try #require(URL(string: "https://example.com/a")), open = URLRequest(url: try #require(URL(string: "http://example.com/a")))
        #expect(Web.redirect(open, from: secure, original: URLRequest(url: secure)) == nil, "Not from a secure connection to one that isn't.")
    }

    @Test("Gives up on an answer that is far too large")
    func tooLarge() async throws {
        let server = try await LocalServer { _ in .init(headers: ["Content-Length": "5000000000"], body: Self.film, hangs: true) }
        let request = URLRequest(url: try server.url("/film.mp4"))
        await #expect(throws: WebProblem.notUnderstood) { try await web.load(request) }
    }

    @Test("Says what is wrong")
    func problems() async throws {
        let server = try await LocalServer { _ in .init(status: 404, body: Data("Nothing here".utf8)) }
        let request = URLRequest(url: try server.url("/film.mp4"))
        await #expect(throws: WebProblem.notFound) { try await web.download(request, nil) { _, _ in } }
        // Nobody listens on this port.
        let nobody = URLRequest(url: try #require(URL(string: "http://127.0.0.1:9/")))
        await #expect(throws: WebProblem.noAnswer("127.0.0.1")) { try await web.load(nobody) }
        let open = URLRequest(url: try #require(URL(string: "http://203.0.113.5/")))
        await #expect(throws: WebProblem.notSecure("203.0.113.5"), "macOS doesn't even try.") { try await web.load(open) }
        #expect(WebProblem(URLError(.notConnectedToInternet), host: "a") == .offline)
        #expect(WebProblem(URLError(.cannotFindHost), host: "a") == .hostNotFound("a"))
        #expect(WebProblem(URLError(.networkConnectionLost), host: "a") == .interrupted(nil))
        #expect(WebProblem(URLError(.timedOut), host: "a") == .noAnswer("a"))
        #expect([401, 403, 404, 429, 500].map(WebProblem.status(of:)) == [.accessDenied, .accessDenied, .notFound, .tooManyRequests, .status(500)])
        for problem: WebProblem in [.offline, .hostNotFound("a"), .noAnswer("a"), .notSecure("a"), .interrupted(nil), .accessDenied, .notFound, .tooManyRequests, .status(1), .notUnderstood] {
            #expect(problem.errorDescription?.isEmpty == false)
        }
    }
}
