import CryptoKit
import Foundation

/// Signs requests for S3 storage, so that the secret key itself is never sent (AWS Signature Version 4).
///
/// The tests use Amazon's own examples.
nonisolated struct S3Signature: Sendable {
    let keyID: String
    let secret: String
    let region: String

    /// Signs a request with headers.
    func sign(_ request: inout URLRequest, at date: Date = .now) {
        guard let url = request.url, let host = Self.host(of: url) else { return }
        let time = Self.time(date), emptyBody = Self.hash(Data())
        request.setValue(time, forHTTPHeaderField: "x-amz-date")
        request.setValue(emptyBody, forHTTPHeaderField: "x-amz-content-sha256")
        var headers = ["host": host, "x-amz-date": time, "x-amz-content-sha256": emptyBody]
        if let range = request.value(forHTTPHeaderField: "Range") { headers["range"] = range }
        let signature = signature(
            method: request.httpMethod ?? "GET", url: url, headers: headers, body: emptyBody, time: time
        )
        request.setValue("""
            AWS4-HMAC-SHA256 Credential=\(keyID)/\(scope(time)),SignedHeaders=\(Self.names(headers)),Signature=\(signature)
            """, forHTTPHeaderField: "Authorization")
    }

    /// Puts the signature into the address itself. Whoever has the address can load the file for a while, without
    /// knowing a key. The video player needs that.
    func signed(_ url: URL, for seconds: Int = 3600, at date: Date = .now) -> URL {
        guard let host = Self.host(of: url), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let time = Self.time(date), headers = ["host": host]
        let items = [
            ("X-Amz-Algorithm", "AWS4-HMAC-SHA256"), ("X-Amz-Credential", "\(keyID)/\(scope(time))"), ("X-Amz-Date", time),
            ("X-Amz-Expires", "\(seconds)"), ("X-Amz-SignedHeaders", Self.names(headers)),
        ]
        parts.percentEncodedQueryItems = (parts.percentEncodedQueryItems ?? [])
            + items.map { URLQueryItem(name: $0, value: Self.encode($1)) }
        guard let unsigned = parts.url else { return url }
        let signature = signature(method: "GET", url: unsigned, headers: headers, body: "UNSIGNED-PAYLOAD", time: time)
        parts.percentEncodedQueryItems?.append(URLQueryItem(name: "X-Amz-Signature", value: signature))
        return parts.url ?? url
    }

    /// Everything except letters, digits and `-._~` is replaced. Foundation has no function with exactly this rule.
    static func encode(_ text: String, keepsSlashes: Bool = false) -> String {
        text.utf8.reduce(into: "") { result, byte in
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
                result.append(Character(UnicodeScalar(byte)))
            case UInt8(ascii: "/") where keepsSlashes: result.append("/")
            default: result += String(format: "%%%02X", byte)
            }
        }
    }

    // MARK: - The recipe

    private func signature(method: String, url: URL, headers: [String: String], body: String, time: String) -> String {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = parts?.percentEncodedPath ?? "", sorted = headers.sorted { $0.key < $1.key }
        let query = (parts?.percentEncodedQueryItems ?? []).map { "\($0.name)=\($0.value ?? "")" }.sorted()
        let request = [
            method, path.isEmpty ? "/" : path, query.joined(separator: "&"),
            sorted.map { "\($0.key):\($0.value)\n" }.joined(), Self.names(headers), body,
        ].joined(separator: "\n")
        let text = ["AWS4-HMAC-SHA256", time, scope(time), Self.hash(Data(request.utf8))].joined(separator: "\n")

        var key = SymmetricKey(data: Data("AWS4\(secret)".utf8))
        for part in [String(time.prefix(8)), region, "s3", "aws4_request"] {
            key = SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: key))
        }
        return Self.hex(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: key))
    }

    private func scope(_ time: String) -> String { "\(time.prefix(8))/\(region)/s3/aws4_request" }

    private static func names(_ headers: [String: String]) -> String { headers.keys.sorted().joined(separator: ";") }

    private static func host(of url: URL) -> String? {
        guard let host = url.host() else { return nil }
        return url.port.map { "\(host):\($0)" } ?? host
    }

    private static func time(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted, timeZone: .gmt))
    }

    private static func hash(_ data: Data) -> String { hex(SHA256.hash(data: data)) }
    private static func hex(_ bytes: some Sequence<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
}
