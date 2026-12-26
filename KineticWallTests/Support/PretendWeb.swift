import Foundation
import Synchronization
import Testing
@testable import KineticWall

/// Answers requests from memory and remembers them. No test uses the internet.
nonisolated final class PretendWeb: Sendable {
    struct Answer: Sendable {
        var status = 200
        var body = Data()
        var headers: [String: String] = [:]

        static func text(_ text: String, status: Int = 200, headers: [String: String] = [:]) -> Answer {
            Answer(status: status, body: Data(text.utf8), headers: headers)
        }
    }

    private let answer: @Sendable (URLRequest) throws -> Answer
    private let asked = Mutex<[URLRequest]>([])

    init(_ answer: @escaping @Sendable (URLRequest) throws -> Answer) { self.answer = answer }

    var requests: [URLRequest] { asked.withLock { $0 } }
    var addresses: [String] { requests.compactMap { $0.url?.absoluteString } }

    /// Gives the same answers to downloads, as files.
    var web: Web {
        Web { [self] request in
            asked.withLock { $0.append(request) }
            let answer = try answer(request), url = try #require(request.url)
            let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)
            return (answer.body, try #require(response))
        } download: { [self] request, _, progress in
            asked.withLock { $0.append(request) }
            let answer = try answer(request)
            guard (200...299).contains(answer.status) else { throw WebProblem.status(of: answer.status) }
            let file = FileManager.default.temporaryDirectory.appending(path: "PretendWeb-\(UUID().uuidString)")
            try answer.body.write(to: file)
            progress(Int64(answer.body.count), Int64(answer.body.count))
            return file
        }
    }
}
