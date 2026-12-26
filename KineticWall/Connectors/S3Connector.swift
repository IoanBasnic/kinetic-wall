import Foundation

/// Where a bucket is.
nonisolated struct S3Settings: Codable, Hashable, Sendable {
    /// Empty for Amazon. Other providers have an address of their own, for example `https://….r2.cloudflarestorage.com`.
    var endpoint = ""
    var region = "us-east-1"
    var bucket = ""
    /// Only what lies in this folder is shown. Empty for everything.
    var folder = ""
    /// Empty for a public bucket.
    var keyID = ""
}

/// Videos in S3 storage: at Amazon, or at any provider that speaks the same language.
nonisolated struct S3Connector: Connector {
    let settings: S3Settings
    let secret: String
    var web = Web()
    /// How many wallpapers a page should have at least, if there are that many.
    var pageSize = 40
    /// A bucket can hold a million other files. After this many requests, the user has to ask for more.
    private static let mostRequests = 10

    private var signature: S3Signature? {
        settings.keyID.isEmpty ? nil : S3Signature(keyID: settings.keyID, secret: secret, region: settings.region)
    }

    /// S3 can't search, so this looks through the names.
    @concurrent func wallpapers(matching text: String, page: String?) async throws -> RemotePage {
        var result = RemotePage(next: page), requests = 0
        repeat {
            let list = try await list(after: result.next)
            result.wallpapers += wallpapers(in: list).filter { text.isEmpty || $0.title.localizedStandardContains(text) }
            result.next = list.next
            requests += 1
        } while result.next != nil && result.wallpapers.count < pageSize && requests < Self.mostRequests
        return result
    }

    @concurrent func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile] {
        guard let url = address(of: wallpaper.id) else { throw WebProblem.notUnderstood }
        // The signature in the address stays valid if an interrupted download goes on later.
        let request = URLRequest(url: signature?.signed(url, for: 24 * 60 * 60) ?? url)
        let ending = (wallpaper.id as NSString).pathExtension
        return [RemoteFile(
            name: String(localized: "Original"), request: request,
            fileName: RemoteFile.fileName(for: wallpaper.title, ending: ending), size: wallpaper.size
        )]
    }

    @concurrent func preview(of wallpaper: RemoteWallpaper) async throws -> URL? {
        address(of: wallpaper.id).map { signature?.signed($0) ?? $0 }
    }

    // MARK: - Addresses

    /// Nil if the settings make no sense.
    private func address(of key: String, query: [(String, String)] = []) -> URL? {
        let bucket = settings.bucket.trimmingCharacters(in: .whitespaces)
        var endpoint = settings.endpoint.trimmingCharacters(in: .whitespaces)
        while endpoint.hasSuffix("/"), !endpoint.hasSuffix("://") { endpoint.removeLast() }
        guard !bucket.isEmpty else { return nil }
        // Amazon wants the bucket in front of the host, but its certificate doesn't cover names with dots. All other
        // providers understand it as the first folder.
        let isInHost = endpoint.isEmpty && !bucket.contains(".")
        let base = endpoint.isEmpty ? "https://\(isInHost ? bucket + "." : "")s3.\(settings.region).amazonaws.com"
            : endpoint.contains("://") ? endpoint : "https://\(endpoint)"
        guard var parts = URLComponents(string: base), parts.host?.isEmpty == false else { return nil }
        parts.percentEncodedPath += (isInHost ? "" : "/" + S3Signature.encode(bucket)) + "/" + S3Signature.encode(key, keepsSlashes: true)
        if !query.isEmpty {
            parts.percentEncodedQueryItems = query.map { URLQueryItem(name: S3Signature.encode($0), value: S3Signature.encode($1)) }
        }
        return parts.url
    }

    /// All videos. A picture with the same name, such as `Lake.jpg` next to `Lake.mp4`, belongs to its video.
    private func wallpapers(in list: S3List) -> [RemoteWallpaper] {
        func name(_ key: String) -> String { (key as NSString).deletingPathExtension }
        func ending(_ key: String) -> String { (key as NSString).pathExtension.lowercased() }
        let pictures = Dictionary(list.files.filter { RemoteFile.pictureEndings.contains(ending($0.key)) }.map { (name($0.key), $0.key) }) { first, _ in first }
        return list.files.compactMap { file in
            guard RemoteFile.endings.contains(ending(file.key)), file.size > 0, let source = address(of: file.key) else { return nil }
            let title = ImportedWallpaper.title(for: URL(filePath: (file.key as NSString).lastPathComponent))
            let picture = pictures[name(file.key)].flatMap { address(of: $0) }.map { signature?.signed($0, for: 24 * 60 * 60) ?? $0 }
            return RemoteWallpaper(id: file.key, source: source, title: title, picture: picture, size: Int64(file.size))
        }
    }

    // MARK: - The list

    private func list(after token: String?) async throws -> S3List {
        let folder = settings.folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var query = [("list-type", "2"), ("max-keys", "1000")]
        if !folder.isEmpty { query.append(("prefix", folder + "/")) }
        if let token { query.append(("continuation-token", token)) }
        guard let url = address(of: "", query: query) else { throw Problem.incomplete }
        var request = URLRequest(url: url)
        signature?.sign(&request)
        let (data, response) = try await web.load(request)
        guard response.isSuccess else { throw Problem(data, response) }
        return try S3List(data)
    }

    /// What S3 says when something is wrong, in words for the user.
    enum Problem: LocalizedError, Equatable {
        case incomplete
        case wrongKey
        case noBucket
        case notAllowed
        case otherRegion(String?)
        case clock
        case other(WebProblem)

        init(_ data: Data, _ response: HTTPURLResponse) {
            let region = response.value(forHTTPHeaderField: "x-amz-bucket-region")
            self = switch S3List.errorCode(in: data) {
            case "InvalidAccessKeyId", "SignatureDoesNotMatch", "AuthorizationQueryParametersError": .wrongKey
            case "NoSuchBucket", "InvalidBucketName": .noBucket
            case "AccessDenied", "AllAccessDisabled": .notAllowed
            case "PermanentRedirect", "TemporaryRedirect", "AuthorizationHeaderMalformed", "IllegalLocationConstraintException": .otherRegion(region)
            case "RequestTimeTooSkewed": .clock
            default: (300...399).contains(response.statusCode) ? .otherRegion(region) : .other(.status(of: response.statusCode))
            }
        }

        var errorDescription: String? {
            switch self {
            case .incomplete: String(localized: "The name of the bucket or the address isn’t right.")
            case .wrongKey: String(localized: "The access key or the secret key isn’t right.")
            case .noBucket: String(localized: "There is no bucket with this name.")
            case .notAllowed: String(localized: "This key may not list the files of this bucket.")
            case .otherRegion(let region?): String(localized: "The bucket is in the region “\(region)”. Change it in the settings of this connector.")
            case .otherRegion(nil): String(localized: "The bucket is in another region. Change it in the settings of this connector.")
            case .clock: String(localized: "The clock of your Mac is wrong. S3 needs the right time.")
            case .other(let problem): problem.errorDescription
            }
        }
    }
}

/// The answer of S3 to the question what is in a bucket.
nonisolated struct S3List {
    struct File: Equatable {
        var key = ""
        var size = 0
    }

    let files: [File]
    let next: String?

    init(_ data: Data) throws {
        let reader = Reader(data)
        guard reader.root == "ListBucketResult" else { throw WebProblem.notUnderstood }
        files = reader.files
        next = reader.values["IsTruncated"] == "true" ? reader.values["NextContinuationToken"] : nil
    }

    static func errorCode(in data: Data) -> String? {
        let reader = Reader(data)
        return reader.root == "Error" ? reader.values["Code"] : nil
    }

    private final class Reader: NSObject, XMLParserDelegate {
        private(set) var root: String?
        /// What stands directly below the root.
        private(set) var values: [String: String] = [:]
        private(set) var files: [File] = []
        private var path: [String] = []
        private var text = ""

        init(_ data: Data) {
            super.init()
            let parser = XMLParser(data: data)
            // Never follows references to other files or servers.
            parser.shouldResolveExternalEntities = false
            parser.delegate = self
            parser.parse()
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if root == nil { root = name }
            path.append(name)
            text = ""
            if path.count == 2, name == "Contents" { files.append(File()) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if path.count == 2 { values[name] = text }
            if path.count == 3, path[1] == "Contents", let last = files.indices.last {
                if name == "Key" { files[last].key = text }
                if name == "Size" { files[last].size = Int(text) ?? 0 }
            }
            path.removeLast()
            text = ""
        }
    }
}
