import Foundation

/// How to ask an API for its videos, and what it calls the parts of its answer.
///
/// `docs/CONNECTORS.md` describes all of it.
nonisolated struct CatalogSettings: Codable, Hashable, Sendable {
    /// May contain `{search}`, `{page}` and `{key}`. They are replaced by what the user searches for, the number of the
    /// page, and the key.
    var address = ""
    /// The header that carries the key. Empty for the usual one, `Authorization: Bearer …`.
    var header = ""
    var fields = Fields()

    /// Names of fields. A dot leads into a field, and a number picks an entry of a list: `files.0.url`.
    struct Fields: Codable, Hashable, Sendable {
        var list = "wallpapers"
        var video = "video"
        var title = "title"
        var creator = "creator"
        var about = "about"
        var picture = "picture"
        var page = "page"
        var width = "width"
        var height = "height"
        var duration = "duration"
        /// The address of the next page. Not needed if the address of the API contains `{page}`.
        var next = "next"
    }
}

/// Videos from any API or JSON file.
nonisolated struct CatalogConnector: Connector {
    let settings: CatalogSettings
    /// Never leaves for any other server than the one of the API.
    var key = ""
    var web = Web()

    private enum Placeholder {
        static let search = "{search}", page = "{page}", key = "{key}"
    }

    @concurrent func wallpapers(matching text: String, page: String?) async throws -> RemotePage {
        let countsPages = settings.address.contains(Placeholder.page), number = page.flatMap(Int.init) ?? 1
        guard let first = Self.url(settings.address, search: text, page: number, key: key) else { throw WebProblem.hostNotFound(settings.address) }
        let url = countsPages ? first : page.flatMap { URL(string: $0) } ?? first
        let (data, response) = try await web.load(request(for: url))
        guard response.isSuccess else { throw WebProblem.status(of: response.statusCode) }
        var result = try Self.read(data, from: url, fields: settings.fields)
        if countsPages { result.next = result.wallpapers.isEmpty ? nil : "\(number + 1)" }
        // Without a place for it in the address, the server doesn't know what the user is looking for.
        if !settings.address.contains(Placeholder.search), !text.isEmpty {
            result.wallpapers.removeAll { wallpaper in
                ![wallpaper.title, wallpaper.creator, wallpaper.about].contains { $0.localizedStandardContains(text) }
            }
        }
        return result
    }

    @concurrent func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile] {
        [RemoteFile(
            name: String(localized: "Original"), request: request(for: wallpaper.source),
            fileName: RemoteFile.fileName(for: wallpaper.title, ending: wallpaper.source.pathExtension)
        )]
    }

    @concurrent func preview(of wallpaper: RemoteWallpaper) async throws -> URL? {
        // The video player can't send the key.
        sendsKey(to: wallpaper.source) ? nil : wallpaper.source
    }

    // MARK: - Asking

    /// Nil if it is no address of a web server.
    static func url(_ address: String, search: String = "", page: Int = 1, key: String = "") -> URL? {
        let address = address.trimmingCharacters(in: .whitespaces)
            .replacing(Placeholder.search, with: S3Signature.encode(search))
            .replacing(Placeholder.page, with: "\(page)")
            .replacing(Placeholder.key, with: S3Signature.encode(key))
        guard let url = URL(string: address), ["https", "http"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false else { return nil }
        return url
    }

    func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        if sendsKey(to: url) {
            let header = settings.header.trimmingCharacters(in: .whitespaces)
            request.setValue(header.isEmpty ? "Bearer \(key)" : key, forHTTPHeaderField: header.isEmpty ? "Authorization" : header)
        }
        return request
    }

    /// An API can name videos on any server. None of them must get to see the key.
    private func sendsKey(to url: URL) -> Bool {
        guard !key.isEmpty, !settings.address.contains(Placeholder.key) else { return false }
        return Self.url(settings.address).map(url.isOnServer) ?? false
    }

    // MARK: - Reading the answer

    /// - Parameter url: Where the answer comes from. It may name files relative to itself.
    static func read(_ data: Data, from url: URL, fields: CatalogSettings.Fields = .init()) throws -> RemotePage {
        guard let answer = try? JSONDecoder().decode(JSONValue.self, from: data),
              // The answer can also be nothing but the list.
              let list = answer.list ?? answer[fields.list]?.list else { throw WebProblem.notUnderstood }
        func link(_ value: JSONValue?) -> URL? {
            guard let text = value?.text, !text.isEmpty, let link = URL(string: text, relativeTo: url)?.absoluteURL,
                  ["https", "http"].contains(link.scheme?.lowercased()) else { return nil }
            return link
        }
        let wallpapers = list.compactMap { entry -> RemoteWallpaper? in
            guard let video = link(entry[fields.video]) else { return nil }
            return RemoteWallpaper(
                id: video.absoluteString, source: video, title: entry[fields.title]?.text ?? ImportedWallpaper.title(for: video),
                creator: entry[fields.creator]?.text ?? "", about: entry[fields.about]?.text ?? "", picture: link(entry[fields.picture]),
                page: link(entry[fields.page]), width: Int(entry[fields.width]?.number ?? 0), height: Int(entry[fields.height]?.number ?? 0),
                duration: entry[fields.duration]?.number ?? 0
            )
        }
        // Entries without a video mean that the names of the fields are wrong.
        guard list.isEmpty || !wallpapers.isEmpty else { throw Problem.noVideos(field: fields.video) }
        return RemotePage(wallpapers: wallpapers, next: link(answer[fields.next])?.absoluteString)
    }

    enum Problem: LocalizedError, Equatable {
        case noVideos(field: String)

        var errorDescription: String? {
            switch self {
            case .noVideos(let field): String(localized: "The answer has a list, but no entry has the address of a video in the field “\(field)”.")
            }
        }
    }
}

/// Any JSON, for answers whose fields are only known when the app runs.
nonisolated enum JSONValue: Decodable, Equatable, Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case decimal(Double)
    case other

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let text = try? value.decode(String.self) {
            self = .string(text)
        } else if let number = try? value.decode(Double.self) {
            self = .decimal(number)
        } else if let list = try? value.decode([JSONValue].self) {
            self = .array(list)
        } else if let object = try? value.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            self = .other
        }
    }

    /// Follows a path such as `files.0.url`.
    subscript(path: String) -> JSONValue? {
        // A name can itself contain a dot.
        if case .object(let fields) = self, let value = fields[path] { return value }
        var value = self
        for part in path.split(separator: ".") {
            switch value {
            case .object(let fields): guard let next = fields[String(part)] else { return nil }; value = next
            case .array(let entries): guard let index = Int(part), entries.indices.contains(index) else { return nil }; value = entries[index]
            default: return nil
            }
        }
        return path.isEmpty ? nil : value
    }

    var list: [JSONValue]? { if case .array(let list) = self { list } else { nil } }

    var text: String? {
        switch self {
        case .string(let text): text
        case .decimal(let number): number.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
        default: nil
        }
    }

    /// Never something that can't be turned into a whole number.
    var number: Double? {
        let number: Double? = switch self {
        case .decimal(let number): number
        case .string(let text): Double(text)
        default: nil
        }
        return number.flatMap { $0.isFinite && (0...1e9).contains($0) ? $0 : nil }
    }
}
