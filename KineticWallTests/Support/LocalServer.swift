import Foundation
import Network
import Synchronization
import Testing

/// A tiny web server that only this Mac can reach. It shows what really happens to a request.
nonisolated final class LocalServer: Sendable {
    struct Request: Sendable {
        let method: String
        let path: String
        /// The names are in lower case.
        let headers: [String: String]
    }

    struct Response: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        /// Claims to send the whole body, but closes the connection after this many bytes.
        var breaksAfter: Int?
        /// Never ends, like a server that is stuck.
        var hangs = false
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "LocalServer")
    private let received = Mutex<[Request]>([])

    /// Starts the server.
    init(_ answer: @escaping @Sendable (Request) -> Response) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: queue)
            read(connection, Data(), answer)
        }
        try await withCheckedThrowingContinuation { (start: CheckedContinuation<Void, any Error>) in
            let isStarted = Mutex(false)
            listener.stateUpdateHandler = { state in
                guard !isStarted.withLock({ $0 }) else { return }
                switch state {
                case .ready:
                    isStarted.withLock { $0 = true }
                    start.resume()
                case .failed(let error):
                    isStarted.withLock { $0 = true }
                    start.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    var requests: [Request] { received.withLock { $0 } }

    func url(_ path: String) throws -> URL {
        let port = try #require(listener.port)
        return try #require(URL(string: "http://127.0.0.1:\(port.rawValue)\(path)"))
    }

    private func read(_ connection: NWConnection, _ earlier: Data, _ answer: @escaping @Sendable (Request) -> Response) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = earlier + (data ?? Data())
            guard let end = all.range(of: Data("\r\n\r\n".utf8)) else {
                return isComplete ? connection.cancel() : read(connection, all, answer)
            }
            let lines = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let first = (lines.first ?? "").split(separator: " ")
            guard first.count > 1 else { return connection.cancel() }
            let headers = lines.dropFirst().compactMap { line in
                line.firstIndex(of: ":").map { (line[..<$0].lowercased(), line[line.index(after: $0)...].trimmingCharacters(in: .whitespaces)) }
            }
            let request = Request(method: String(first[0]), path: String(first[1]), headers: Dictionary(headers) { $1 })
            received.withLock { $0.append(request) }
            send(answer(request), over: connection)
        }
    }

    private func send(_ response: Response, over connection: NWConnection) {
        var headers = response.headers
        headers["Content-Length"] = headers["Content-Length"] ?? "\(response.body.count)"
        headers["Connection"] = "close"
        var data = Data("HTTP/1.1 \(response.status) Answer\r\n\(headers.map { "\($0): \($1)\r\n" }.joined())\r\n".utf8)
        data += response.body.prefix(response.breaksAfter ?? .max)
        connection.send(content: data, isComplete: !response.hangs, completion: .contentProcessed { _ in
            if !response.hangs { connection.cancel() }
        })
    }
}
