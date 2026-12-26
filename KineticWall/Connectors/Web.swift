import Foundation
import Synchronization

/// Loads things from the internet. Nothing else in the app does, and only the user's connectors use it.
nonisolated struct Web: Sendable {
    /// The answer of a server, whatever its status is.
    var load: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse) = Web.load

    /// Loads a file into a temporary folder.
    ///
    /// The second parameter continues an interrupted download. The third is told how many bytes are there, and how
    /// many there will be, as far as the server says so.
    var download: @Sendable (URLRequest, Data?, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL = Web.download

    /// Leaves nothing behind: no cookies, no cache, no identifiers.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 30
        // A large video may take its time.
        settings.timeoutIntervalForResource = 24 * 60 * 60
        settings.httpAdditionalHeaders = ["User-Agent": AppInfo.name]
        return URLSession(configuration: settings)
    }()

    /// No list and no picture is larger. Someone may enter the address of a film instead of a list.
    static let mostBytes: Int64 = 32_000_000

    @concurrent
    private static func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await translatingProblems(of: request) {
            let watcher = TaskWatcher(limit: mostBytes)
            do {
                let (data, response) = try await session.data(for: request, delegate: watcher)
                guard let response = response as? HTTPURLResponse else { throw WebProblem.notUnderstood }
                return (data, response)
            } catch let error as URLError where error.code == .cancelled && watcher.isOverLimit {
                throw WebProblem.notUnderstood
            }
        }
    }

    @concurrent
    private static func download(
        _ request: URLRequest, continuing earlier: Data?, _ progress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> URL {
        try await translatingProblems(of: request) {
            let watcher = TaskWatcher(progress: progress)
            let (file, response) = if let earlier {
                try await session.download(resumeFrom: earlier, delegate: watcher)
            } else {
                try await session.download(for: request, delegate: watcher)
            }
            guard let response = response as? HTTPURLResponse else { throw WebProblem.notUnderstood }
            guard response.isSuccess else {
                try? FileManager.default.removeItem(at: file)
                throw WebProblem.status(of: response.statusCode)
            }
            return file
        }
    }

    /// Turns the errors of macOS into sentences that help.
    private static func translatingProblems<Value>(
        of request: URLRequest, _ work: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await work()
        } catch let error as URLError where error.code != .cancelled {
            throw WebProblem(error, host: request.url?.host() ?? "")
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
    }
}

/// Looks after one request: how far it is, how much it may load, and where it may be sent on to.
private nonisolated final class TaskWatcher: NSObject, URLSessionTaskDelegate, Sendable {
    private let limit: Int64
    private let progress: @Sendable (Int64, Int64?) -> Void
    private let state = Mutex<(observation: NSKeyValueObservation?, isOverLimit: Bool)>((nil, false))

    init(limit: Int64 = .max, progress: @escaping @Sendable (Int64, Int64?) -> Void = { _, _ in }) {
        self.limit = limit
        self.progress = progress
    }

    var isOverLimit: Bool { state.withLock { $0.isOverLimit } }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.observe(\.countOfBytesReceived) { [weak self] task, _ in self?.check(task) }
        state.withLock { $0.observation = observation }
    }

    private func check(_ task: URLSessionTask) {
        let received = task.countOfBytesReceived, total = task.countOfBytesExpectedToReceive
        if max(received, total) > limit {
            state.withLock { $0.isOverLimit = true }
            task.cancel()
        } else {
            progress(received, total > 0 ? total : nil)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Web.redirect(request, from: response.url, original: task.originalRequest))
    }
}

nonisolated extension Web {
    /// A server may send a request on to another place. A key must not go along to another server. By itself, macOS
    /// removes only the header `Authorization`, and even on the way to the same server.
    ///
    /// - Returns: Nil if the new place isn't as secure as the one before.
    static func redirect(_ request: URLRequest, from previous: URL?, original: URLRequest?) -> URLRequest? {
        guard let target = request.url, let previous, let original, let first = original.url else { return nil }
        if previous.scheme?.lowercased() == "https", target.scheme?.lowercased() != "https" { return nil }
        var request = request
        for (header, value) in original.allHTTPHeaderFields ?? [:] {
            request.setValue(target.isOnServer(of: first) ? value : nil, forHTTPHeaderField: header)
        }
        return request
    }
}

nonisolated extension URL {
    /// Whether both addresses lead to the same server in the same way.
    func isOnServer(of other: URL) -> Bool {
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        return scheme?.lowercased() == other.scheme?.lowercased() && host()?.lowercased() == other.host()?.lowercased() && port(self) == port(other)
    }
}

nonisolated extension HTTPURLResponse {
    var isSuccess: Bool { (200...299).contains(statusCode) }
}

/// Why something from the internet can't be used, in words for the user.
nonisolated enum WebProblem: LocalizedError, Equatable {
    case offline
    case hostNotFound(String)
    case noAnswer(String)
    case notSecure(String)
    /// The rest of an interrupted download can be loaded later.
    case interrupted(Data?)
    case accessDenied
    case notFound
    case tooManyRequests
    case status(Int)
    case notUnderstood

    init(_ error: URLError, host: String) {
        self = switch error.code {
        case .notConnectedToInternet, .dataNotAllowed: .offline
        case .cannotFindHost, .dnsLookupFailed, .badURL, .unsupportedURL: .hostNotFound(host)
        case .networkConnectionLost: .interrupted(error.downloadTaskResumeData)
        case .appTransportSecurityRequiresSecureConnection, .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
             .clientCertificateRejected, .clientCertificateRequired: .notSecure(host)
        default: error.downloadTaskResumeData.map { .interrupted($0) } ?? .noAnswer(host)
        }
    }

    /// - Parameter code: The status of an answer that is no success.
    static func status(of code: Int) -> WebProblem {
        switch code {
        case 401, 403: .accessDenied
        case 404, 410: .notFound
        case 429: .tooManyRequests
        default: .status(code)
        }
    }

    var errorDescription: String? {
        switch self {
        case .offline: String(localized: "Your Mac isn’t connected to the internet.")
        case .hostNotFound(let host): String(localized: "“\(host)” can’t be found. Check the address.")
        case .noAnswer(let host): String(localized: "“\(host)” doesn’t answer. Try again later.")
        case .notSecure(let host): String(localized: "The connection to “\(host)” isn’t secure. Use an address that begins with https.")
        case .interrupted: String(localized: "The connection was lost.")
        case .accessDenied: String(localized: "Access was denied. Check the key.")
        case .notFound: String(localized: "It isn’t there any more.")
        case .tooManyRequests: String(localized: "That were too many requests in a short time. Wait a minute and try again.")
        case .status(let code): String(localized: "The server reports error \(code).")
        case .notUnderstood: String(localized: "The answer can’t be understood. Is this the right address?")
        }
    }
}
