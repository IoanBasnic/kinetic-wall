import Foundation

/// The videos of NASA's Image and Video Library. It needs no account and no key.
nonisolated struct NASAConnector: Connector {
    var web = Web()

    private static let root = "https://images-api.nasa.gov"
    /// What a first look around shows. Without any words, the library answers with talks and interviews.
    static let firstLook = "earth from space"

    @concurrent func wallpapers(matching text: String, page: String?) async throws -> RemotePage {
        let number = page.flatMap(Int.init) ?? 1
        var parts = URLComponents(string: Self.root + "/search")
        parts?.queryItems = [
            URLQueryItem(name: "q", value: text.isEmpty ? Self.firstLook : text), URLQueryItem(name: "media_type", value: "video"),
            URLQueryItem(name: "page_size", value: "48"), URLQueryItem(name: "page", value: "\(number)"),
        ]
        let answer: Answer = try await load(parts?.url)
        return RemotePage(
            wallpapers: answer.collection.items.compactMap(Self.wallpaper),
            next: answer.collection.links?.contains { $0.rel == "next" } == true ? "\(number + 1)" : nil
        )
    }

    /// NASA keeps each video in several sizes, but doesn't say how large they are. So each one is asked.
    @concurrent func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile] {
        let versions = try await versions(of: wallpaper)
        return await withTaskGroup(of: (Int, RemoteFile).self) { group in
            for (index, version) in versions.enumerated() where version.name != nil {
                group.addTask {
                    var question = URLRequest(url: version.url)
                    question.httpMethod = "HEAD"
                    let length = try? await web.load(question).1.value(forHTTPHeaderField: "Content-Length")
                    return (index, RemoteFile(
                        name: version.name ?? "", request: URLRequest(url: version.url),
                        fileName: RemoteFile.fileName(for: wallpaper.title, ending: version.url.pathExtension), size: length.flatMap(Int64.init)
                    ))
                }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    @concurrent func preview(of wallpaper: RemoteWallpaper) async throws -> URL? {
        // The smaller ones come last.
        try await versions(of: wallpaper).last?.url
    }

    // MARK: - The interface of NASA

    private struct Answer: Decodable {
        let collection: Collection
    }

    private struct Collection: Decodable {
        let items: [Item]
        let links: [Link]?
    }

    private struct Item: Decodable {
        let href: String
        let data: [Details]?
        let links: [Link]?
    }

    private struct Details: Decodable {
        let nasa_id: String
        let title: String?
        let description: String?
        let photographer: String?
        let secondary_creator: String?
        let center: String?
    }

    private struct Link: Decodable {
        let href: String
        let rel: String?
        let width: Int?
    }

    private static func wallpaper(_ item: Item) -> RemoteWallpaper? {
        guard let details = item.data?.first, let page = url("https://images.nasa.gov/details/" + S3Signature.encode(details.nasa_id)) else { return nil }
        // Large enough for a tile on any display, and not larger.
        let pictures = item.links?.filter { ["preview", "alternate"].contains($0.rel) && $0.href.hasSuffix(".jpg") } ?? []
        let picture = pictures.first { $0.width ?? 0 >= 640 } ?? pictures.first { $0.rel == "preview" } ?? pictures.first
        let people = [details.photographer, details.secondary_creator].compactMap(\.self).first { !$0.isEmpty }
        return RemoteWallpaper(
            id: details.nasa_id, source: page, title: details.title ?? details.nasa_id, creator: people.map { "NASA/\($0)" } ?? "NASA",
            about: details.description ?? "", picture: picture.flatMap { url($0.href) }, page: page, style: .space
        )
    }

    /// From the best to the smallest. Those without a name are only good for a preview.
    private static let versions: [(ending: String, name: String?)] = [
        ("orig", String(localized: "Original")), ("large", String(localized: "Large")), ("medium", String(localized: "Medium")),
        ("small", String(localized: "Small")), ("preview", nil), ("mobile", nil),
    ]

    private func versions(of wallpaper: RemoteWallpaper) async throws -> [(name: String?, url: URL)] {
        let answer: Answer = try await load(Self.url(Self.root + "/asset/" + S3Signature.encode(wallpaper.id)))
        let files = answer.collection.items.compactMap { Self.url($0.href) }.filter { RemoteFile.endings.contains($0.pathExtension.lowercased()) }
        return Self.versions.flatMap { ending, name in
            files.filter { $0.deletingPathExtension().lastPathComponent.hasSuffix("~" + ending) }.map { (name, $0) }
        }
    }

    private func load<Value: Decodable>(_ url: URL?) async throws -> Value {
        guard let url else { throw WebProblem.notUnderstood }
        let (data, response) = try await web.load(URLRequest(url: url))
        guard response.isSuccess else { throw WebProblem.status(of: response.statusCode) }
        guard let value = try? JSONDecoder().decode(Value.self, from: data) else { throw WebProblem.notUnderstood }
        return value
    }

    /// NASA names its files with spaces and without the "s" in https.
    static func url(_ text: String) -> URL? {
        let secure = text.hasPrefix("http://") ? "https://" + text.dropFirst(7) : text
        return URL(string: secure, encodingInvalidCharacters: true)
    }
}
