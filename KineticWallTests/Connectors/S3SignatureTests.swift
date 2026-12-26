import Foundation
import Testing
@testable import KineticWall

/// The examples come from Amazon's documentation, with its example keys and the signatures they must lead to:
/// "Authenticating requests (AWS Signature Version 4)" in the user guide of S3.
@Suite("S3 signature")
struct S3SignatureTests {
    private let signature = S3Signature(
        keyID: "AKIAIOSFODNN7EXAMPLE", secret: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", region: "us-east-1"
    )
    private let date = Date(timeIntervalSince1970: 1_369_353_600)

    @Test("Requests get the signatures from Amazon's examples", arguments: [
        ("test.txt", "bytes=0-9", "host;range;x-amz-content-sha256;x-amz-date", "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"),
        ("?lifecycle", nil, "host;x-amz-content-sha256;x-amz-date", "fea454ca298b7da1c68078a5d1bdbfbbe0d65c699e0f91ac7a200a0136783543"),
        ("?max-keys=2&prefix=J", nil, "host;x-amz-content-sha256;x-amz-date", "34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7"),
    ])
    func header(path: String, range: String?, headers: String, expected: String) throws {
        var request = URLRequest(url: try #require(URL(string: "https://examplebucket.s3.amazonaws.com/" + path)))
        request.setValue(range, forHTTPHeaderField: "Range")
        signature.sign(&request, at: date)
        #expect(request.value(forHTTPHeaderField: "Authorization") == """
            AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request,SignedHeaders=\(headers),Signature=\(expected)
            """)
        #expect(request.value(forHTTPHeaderField: "x-amz-date") == "20130524T000000Z")
    }

    @Test("An address gets the signature from Amazon's example")
    func address() throws {
        let url = signature.signed(try #require(URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")), for: 86400, at: date)
        #expect(url.absoluteString == """
            https://examplebucket.s3.amazonaws.com/test.txt?X-Amz-Algorithm=AWS4-HMAC-SHA256\
            &X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request&X-Amz-Date=20130524T000000Z&X-Amz-Expires=86400\
            &X-Amz-SignedHeaders=host&X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404
            """)
    }

    @Test("Only letters, digits and -._~ stay as they are")
    func encoding() {
        #expect(S3Signature.encode("Az09-._~") == "Az09-._~")
        #expect(S3Signature.encode("a b+c/d&é") == "a%20b%2Bc%2Fd%26%C3%A9")
        #expect(S3Signature.encode("my folder/été.mp4", keepsSlashes: true) == "my%20folder/%C3%A9t%C3%A9.mp4")
    }
}
