import Foundation
import Testing
@testable import KineticWall

@MainActor
@Suite("Connections")
struct ConnectionsTests {
    private let defaults = TemporaryDefaults()
    private let keychain = PretendKeychain()
    private let web = PretendWeb { _ in .text(#"[{"video": "a.mp4"}]"#) }

    private func connections() -> Connections { Connections(defaults: defaults, keychain: keychain.keychain, web: web.web) }

    private func api(_ name: String) -> Connection { Connection(name: name, service: .catalog(CatalogSettings(address: "https://example.com/list"))) }

    @Test("Remembers connections, but keeps their keys only in the keychain")
    func remembering() async throws {
        let first = connections(), storage = Connection(name: "Walls", service: .s3(S3Settings(endpoint: "https://nas.local", bucket: "walls", keyID: "ID")))
        try await first.save(storage, key: "TOP-SECRET")
        try await first.save(api("List"), key: "")
        try await first.save(Connection(name: "NASA", service: .nasa), key: nil)
        #expect(defaults.string(forKey: "connectors")?.contains("TOP-SECRET") == false)
        #expect(keychain.keys == [storage.id: "TOP-SECRET"])

        let second = connections()
        #expect(second.all == first.all)
        #expect(second.all.map(\.name) == ["Walls", "List", "NASA"])
        #expect(second.all.map(\.hasKey) == [true, false, false])
        let saved = try #require(second[storage.id])
        let connector = try #require(try await second.connector(for: saved) as? S3Connector)
        #expect(connector.secret == "TOP-SECRET" && connector.settings.bucket == "walls")
    }

    @Test("Opens the keychain only when a key is needed, and only once")
    func opening() async throws {
        let first = connections(), withKey = api("With")
        try await first.save(withKey, key: "k")
        let before = keychain.loads, second = connections()
        try await second.save(api("Without"), key: "")
        let last = try #require(second.all.last)
        _ = try await second.connector(for: last)
        #expect(keychain.loads == before, "Otherwise macOS could ask for a password without any reason.")
        let saved = try #require(second[withKey.id])
        for _ in 0..<3 { _ = try await second.connector(for: saved) }
        #expect(keychain.loads == before + 1)
    }

    @Test("Changes and removes a connection together with its key")
    func changing() async throws {
        let connections = connections(), one = api("One"), two = api("Two")
        try await connections.save(one, key: "1")
        try await connections.save(two, key: "2")
        var changed = try #require(connections[one.id])
        changed.name = "First"
        try await connections.save(changed, key: nil)
        #expect(connections.all.map(\.name) == ["First", "Two"])
        #expect(keychain.keys == [one.id: "1", two.id: "2"], "Without a new key, the old one stays.")
        try await connections.save(try #require(connections[one.id]), key: "")
        #expect(connections[one.id]?.hasKey == false && keychain.keys == [two.id: "2"])
        await connections.remove(try #require(connections[two.id]))
        #expect(connections.all.map(\.name) == ["First"] && keychain.keys.isEmpty)
        #expect(self.connections().all.map(\.name) == ["First"])
    }

    @Test("Saves nothing if the keychain stays closed")
    func lockedKeychain() async throws {
        let connections = connections()
        keychain.setLocked(true)
        await #expect(throws: Keychain.Problem.locked(-128)) { try await connections.save(api("One"), key: "1") }
        #expect(connections.all.isEmpty)
        // The user may simply have clicked the wrong button.
        keychain.setLocked(false)
        try await connections.save(api("One"), key: "1")
        #expect(connections.all.count == 1)
        #expect(Keychain.Problem.locked(-128).errorDescription?.contains("keychain") == true)
    }

    @Test("Offers NASA and Pixabay only once")
    func kinds() async throws {
        let connections = connections()
        #expect(connections.available == [.nasa, .pixabay, .s3, .catalog])
        for kind in Service.Kind.allCases {
            try await connections.save(Connection(name: "\(kind)", service: kind.empty), key: nil)
            #expect(connections.all.last?.service.kind == kind)
        }
        #expect(connections.available == [.s3, .catalog])
    }

    @Test("Ignores what a later version may add")
    func unknownService() {
        defaults.set(#"[{"id": "00000000-0000-0000-0000-000000000001", "name": "New", "hasKey": false, "service": {"future": {}}}, {"id": "00000000-0000-0000-0000-000000000002", "name": "NASA", "hasKey": false, "service": {"nasa": {}}}]"#, forKey: "connectors")
        #expect(connections().all.map(\.name) == ["NASA"])
        defaults.set("nonsense", forKey: "connectors")
        #expect(connections().all.isEmpty)
    }

    @Test("Uses the real keychain")
    func realKeychain() throws {
        let keychain = Keychain(service: "test.kineticwall.\(UUID().uuidString)"), (one, two) = (UUID(), UUID())
        defer { try? keychain.save([:]) }
        #expect(try keychain.load() == [:])
        try keychain.save([one: "first"])
        try keychain.save([one: "first", two: "zweiter Schlüssel"])
        #expect(try keychain.load() == [one: "first", two: "zweiter Schlüssel"])
        try keychain.save([:])
        #expect(try keychain.load() == [:])
    }
}
