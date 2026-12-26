import CryptoKit
import Foundation

/// The stock videos of Pixabay, with the user's own free key.
///
/// Its rules: say where the videos come from, keep each answer for a day, and don't download in bulk.
nonisolated struct PixabayConnector: Connector {
    let key: String
    var web = Web()
    var answers = StoredAnswers.standard

    private static let root = "https://pixabay.com/api/videos/"
    private static let perPage = 48

    @concurrent func wallpapers(matching text: String, page: String?) async throws -> RemotePage {
        let number = page.flatMap(Int.init) ?? 1
        var parts = URLComponents(string: Self.root)
        parts?.queryItems = [
            // More than 100 characters are not allowed.
            URLQueryItem(name: "q", value: String(text.prefix(100))), URLQueryItem(name: "safesearch", value: "true"),
            URLQueryItem(name: "order", value: "popular"), URLQueryItem(name: "min_width", value: "1920"),
            URLQueryItem(name: "per_page", value: "\(Self.perPage)"), URLQueryItem(name: "page", value: "\(number)"),
        ]
        guard let question = parts?.url else { throw WebProblem.notUnderstood }
        let data = try await answers.answer(to: question) {
            parts?.queryItems?.append(URLQueryItem(name: "key", value: key))
            guard let url = parts?.url else { throw WebProblem.notUnderstood }
            let (data, response) = try await web.load(URLRequest(url: url))
            guard response.isSuccess else {
                // Pixabay answers a wrong key with "bad request".
                throw response.statusCode == 400 ? Problem.wrongKey : WebProblem.status(of: response.statusCode)
            }
            return data
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw WebProblem.notUnderstood }
        return RemotePage(
            wallpapers: answer.hits.compactMap(\.wallpaper), next: number * Self.perPage < answer.totalHits ? "\(number + 1)" : nil
        )
    }

    @concurrent func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile] {
        try await versions(of: wallpaper).map { version in
            RemoteFile(
                name: "\(version.width) × \(version.height)", request: URLRequest(url: version.url),
                fileName: RemoteFile.fileName(for: wallpaper.title, ending: "mp4"), size: version.size > 0 ? Int64(version.size) : nil
            )
        }
    }

    @concurrent func preview(of wallpaper: RemoteWallpaper) async throws -> URL? { try await versions(of: wallpaper).last?.url }

    enum Problem: LocalizedError {
        case wrongKey
        var errorDescription: String? { String(localized: "Pixabay doesn’t know this key. You find yours on pixabay.com/api/docs after signing in.") }
    }

    // MARK: - The interface of Pixabay

    private struct Answer: Decodable {
        let totalHits: Int
        let hits: [Hit]
    }

    private struct Hit: Decodable {
        let id: Int
        let pageURL: String
        let tags: String?
        let duration: Double?
        let user: String?
        let videos: [String: Version]

        /// From the best to the smallest. Not every video exists in 4K; its address is empty then.
        var versions: [(url: URL, width: Int, height: Int, size: Int)] {
            ["large", "medium", "small", "tiny"].compactMap { videos[$0] }.compactMap { version in
                guard let url = URL(string: version.url ?? ""), url.scheme == "https" else { return nil }
                return (url, version.width ?? 0, version.height ?? 0, version.size ?? 0)
            }
        }

        var wallpaper: RemoteWallpaper? {
            guard let page = URL(string: pageURL), let best = versions.first else { return nil }
            // There are no titles, only words that describe the video.
            let words = (tags ?? "").split(separator: ",").prefix(3).map { $0.trimmingCharacters(in: .whitespaces) }
            let title = words.isEmpty ? "Pixabay \(id)" : words.joined(separator: ", ").capitalized(with: nil)
            let picture = ["small", "medium", "tiny", "large"].lazy.compactMap { videos[$0]?.thumbnail }.first { !$0.isEmpty }
            return RemoteWallpaper(
                id: "\(id)", source: page, title: title, creator: user ?? "", about: tags ?? "", picture: picture.flatMap { URL(string: $0) },
                page: page, width: best.width, height: best.height, duration: duration ?? 0
            )
        }
    }

    private struct Version: Decodable {
        let url: String?
        let width: Int?
        let height: Int?
        let size: Int?
        let thumbnail: String?
    }

    /// The addresses of the files are in the answer to the search. The rules want it to be kept, so nothing has to
    /// be asked again.
    private func versions(of wallpaper: RemoteWallpaper) async throws -> [(url: URL, width: Int, height: Int, size: Int)] {
        var parts = URLComponents(string: Self.root)
        parts?.queryItems = [URLQueryItem(name: "id", value: wallpaper.id)]
        guard let question = parts?.url else { throw WebProblem.notUnderstood }
        let data = try await answers.answer(to: question) {
            parts?.queryItems?.append(URLQueryItem(name: "key", value: key))
            guard let url = parts?.url else { throw WebProblem.notUnderstood }
            let (data, response) = try await web.load(URLRequest(url: url))
            guard response.isSuccess else { throw response.statusCode == 400 ? Problem.wrongKey : WebProblem.status(of: response.statusCode) }
            return data
        }
        guard let hit = try? JSONDecoder().decode(Answer.self, from: data).hits.first else { throw WebProblem.notFound }
        return hit.versions
    }
}

/// Keeps the answers of a service for a day.
nonisolated struct StoredAnswers: Sendable {
    let folder: URL
    var now: @Sendable () -> Date = { .now }
    static let lifetime: TimeInterval = 24 * 60 * 60

    static let standard = StoredAnswers(folder: AppInfo.cacheFolder.appending(path: "Connectors", directoryHint: .isDirectory))

    /// - Parameter question: Without a key, because it ends up in a file name.
    func answer(to question: URL, from service: () async throws -> Data) async throws -> Data {
        let name = SHA256.hash(data: Data(question.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: name + ".json", directoryHint: .notDirectory)
        if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           now().timeIntervalSince(date) < Self.lifetime, let data = try? Data(contentsOf: file) { return data }
        let data = try await service()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }

    func removeAll() { try? FileManager.default.removeItem(at: folder) }
}
