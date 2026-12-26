import Foundation
import Testing
@testable import KineticWall

@Suite("S3 storage")
struct S3ConnectorTests {
    private static func list(_ files: [(String, Int)], next: String? = nil) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/"><Name>walls</Name><Prefix></Prefix><KeyCount>\(files.count)</KeyCount>
        <MaxKeys>1000</MaxKeys><IsTruncated>\(next != nil)</IsTruncated>\(next.map { "<NextContinuationToken>\($0)</NextContinuationToken>" } ?? "")
        \(files.map { """
        <Contents><Key>\($0.0)</Key><LastModified>2026-12-24T10:00:00.000Z</LastModified><ETag>&quot;abc&quot;</ETag><Size>\($0.1)</Size>\
        <Owner><ID>1</ID><DisplayName>someone</DisplayName></Owner><StorageClass>STANDARD</StorageClass></Contents>
        """ }.joined())
        </ListBucketResult>
        """
    }

    private static func connector(_ web: PretendWeb, _ change: (inout S3Settings) -> Void = { _ in }) -> S3Connector {
        var settings = S3Settings(region: "eu-central-1", bucket: "walls", keyID: "KEY")
        change(&settings)
        return S3Connector(settings: settings, secret: "SECRET", web: web.web)
    }

    @Test("Shows the videos of a bucket and nothing else")
    func videos() async throws {
        let web = PretendWeb { _ in
            .text(Self.list([("Calm_Lake.MP4", 100), ("notes.txt", 5), ("trips/", 0), ("trips/Alps &amp; Sea.mov", 200), ("empty.mp4", 0)]))
        }
        let page = try await Self.connector(web).wallpapers(matching: "", page: nil)
        #expect(page.wallpapers.map(\.title) == ["Calm Lake", "Alps & Sea"])
        #expect(page.wallpapers.map(\.id) == ["Calm_Lake.MP4", "trips/Alps & Sea.mov"])
        #expect(page.next == nil)
        let request = try #require(web.requests.first)
        #expect(request.url?.absoluteString == "https://walls.s3.eu-central-1.amazonaws.com/?list-type=2&max-keys=1000")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("/eu-central-1/s3/aws4_request") == true)
    }

    @Test("Finds the address of the bucket at every provider", arguments: [
        ("", "walls", "https://walls.s3.eu-central-1.amazonaws.com/a%20b.mp4"),
        // The certificate of Amazon doesn't cover names with dots.
        ("", "my.walls", "https://s3.eu-central-1.amazonaws.com/my.walls/a%20b.mp4"),
        ("https://123.r2.cloudflarestorage.com/", "walls", "https://123.r2.cloudflarestorage.com/walls/a%20b.mp4"),
        ("s3.eu-central-003.backblazeb2.com", "walls", "https://s3.eu-central-003.backblazeb2.com/walls/a%20b.mp4"),
        ("http://192.168.1.20:9000", "walls", "http://192.168.1.20:9000/walls/a%20b.mp4"),
    ])
    func addresses(endpoint: String, bucket: String, expected: String) async throws {
        let web = PretendWeb { _ in .text(Self.list([("a b.mp4", 1)])) }
        let connector = Self.connector(web) { $0.endpoint = endpoint; $0.bucket = bucket; $0.keyID = "" }
        let wallpaper = try #require(try await connector.wallpapers(matching: "", page: nil).wallpapers.first)
        #expect(wallpaper.source.absoluteString == expected)
        #expect(try await connector.preview(of: wallpaper)?.absoluteString == expected, "A public bucket needs no signature.")
        #expect(web.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Signs the addresses of private files, and never shows the secret key")
    func signedFiles() async throws {
        let web = PretendWeb { _ in .text(Self.list([("Lake.mp4", 1234)])) }, connector = Self.connector(web)
        let wallpaper = try #require(try await connector.wallpapers(matching: "", page: nil).wallpapers.first)
        let file = try #require(try await connector.files(of: wallpaper).first), url = try #require(file.request.url?.absoluteString)
        #expect(url.hasPrefix("https://walls.s3.eu-central-1.amazonaws.com/Lake.mp4?X-Amz-Algorithm=") && url.contains("X-Amz-Signature="))
        #expect(!url.contains("SECRET"))
        #expect(!wallpaper.source.absoluteString.contains("X-Amz"), "A signature would make the same video look like a new one every time.")
        #expect(file.size == 1234)
        #expect(file.fileName == "Lake.mp4")
    }

    @Test("Uses a picture with the same name as a video")
    func pictures() async throws {
        let web = PretendWeb { _ in .text(Self.list([("a/Lake.JPG", 1), ("a/Lake.mp4", 1), ("b/Lake.mp4", 1), ("b/Sea.png", 1)])) }
        let wallpapers = try await Self.connector(web).wallpapers(matching: "", page: nil).wallpapers
        #expect(wallpapers.map { $0.picture?.path() } == ["/a/Lake.JPG", nil])
        #expect(wallpapers[0].picture?.query()?.contains("X-Amz-Signature=") == true)
    }

    @Test("Goes on until a page is full, and searches the names")
    func paging() async throws {
        let web = PretendWeb { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("continuation-token=two%2B") { return .text(Self.list([("Sea 2.mp4", 1), ("Hill.mp4", 1)], next: "three")) }
            if url.contains("continuation-token=three") { return .text(Self.list([("Sea 3.mp4", 1)])) }
            return .text(Self.list([("Sea 1.mp4", 1), ("cat.jpg", 1)], next: "two+"))
        }
        var connector = Self.connector(web) { $0.folder = "/films/" }
        connector.pageSize = 2
        let first = try await connector.wallpapers(matching: "sea", page: nil)
        #expect(first.wallpapers.map(\.title) == ["Sea 1", "Sea 2"])
        #expect(first.next == "three")
        #expect(web.addresses.allSatisfy { $0.contains("prefix=films%2F") })
        let second = try await connector.wallpapers(matching: "sea", page: first.next)
        #expect(second == RemotePage(wallpapers: second.wallpapers, next: nil))
        #expect(second.wallpapers.map(\.title) == ["Sea 3"])
    }

    @Test("Stops looking after a while if a bucket is full of other files")
    func manyOtherFiles() async throws {
        let web = PretendWeb { _ in .text(Self.list([("a.jpg", 1)], next: "more")) }
        let page = try await Self.connector(web).wallpapers(matching: "", page: nil)
        #expect(page == RemotePage(wallpapers: [], next: "more"))
        #expect(web.requests.count == 10)
    }

    @Test("Says what is wrong", arguments: [
        (403, "InvalidAccessKeyId", [:], S3Connector.Problem.wrongKey), (403, "SignatureDoesNotMatch", [:], .wrongKey),
        (404, "NoSuchBucket", [:], .noBucket), (403, "AccessDenied", [:], .notAllowed),
        (301, "PermanentRedirect", ["x-amz-bucket-region": "us-west-2"], .otherRegion("us-west-2")),
        (400, "AuthorizationHeaderMalformed", [:], .otherRegion(nil)), (403, "RequestTimeTooSkewed", [:], .clock),
        (503, "SlowDown", [:], .other(.status(503))), (429, "", [:], .other(.tooManyRequests)),
    ])
    func problems(status: Int, code: String, headers: [String: String], expected: S3Connector.Problem) async {
        let web = PretendWeb { _ in .text("<?xml version=\"1.0\"?><Error><Code>\(code)</Code><Message>No.</Message></Error>", status: status, headers: headers) }
        await #expect(throws: expected) { try await Self.connector(web).wallpapers(matching: "", page: nil) }
        #expect(expected.errorDescription?.isEmpty == false)
    }

    @Test("Doesn't take a web page for a bucket")
    func otherServer() async {
        let web = PretendWeb { _ in .text("<!DOCTYPE html><html><body><p>Hello</body></html>") }
        await #expect(throws: WebProblem.notUnderstood) { try await Self.connector(web).wallpapers(matching: "", page: nil) }
        await #expect(throws: S3Connector.Problem.incomplete) {
            try await Self.connector(web) { $0.bucket = " " }.wallpapers(matching: "", page: nil)
        }
        await #expect(throws: S3Connector.Problem.incomplete) {
            try await Self.connector(web) { $0.endpoint = "https://" }.wallpapers(matching: "", page: nil)
        }
    }
}
