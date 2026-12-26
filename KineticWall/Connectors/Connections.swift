import Foundation
import Observation
import OSLog

/// The user's connectors. Remembers them, and keeps their keys in the keychain.
@Observable
final class Connections {
    private(set) var all: [Connection]
    @ObservationIgnored let web: Web
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keychain: Keychain
    /// Read once, when a key is needed for the first time.
    @ObservationIgnored private var keys: [UUID: String]?
    /// What the user found last. It is still there when they come back to a connector.
    @ObservationIgnored private var browsers: [UUID: Browser] = [:]

    private static let key = "connectors"

    init(defaults: UserDefaults = .standard, keychain: Keychain = Keychain(), web: Web = Web()) {
        self.defaults = defaults
        self.keychain = keychain
        self.web = web
        all = Self.read(defaults.string(forKey: Self.key))
    }

    subscript(id: UUID) -> Connection? { all.first { $0.id == id } }

    /// What can still be added.
    var available: [Service.Kind] {
        Service.Kind.allCases.filter { kind in kind.canExistTwice || !all.contains { $0.service.kind == kind } }
    }

    // MARK: - Using them

    /// - Parameter key: Tries another key than the one in the keychain.
    func connector(for connection: Connection, key: String? = nil) async throws -> any Connector {
        if let key { return connection.service.connector(key: key, web: web) }
        return connection.service.connector(key: connection.hasKey ? try await loadKeys()[connection.id] ?? "" : "", web: web)
    }

    func browser(for connection: Connection) -> Browser {
        if let browser = browsers[connection.id], browser.connection == connection { return browser }
        let browser = Browser(connection: connection) { [weak self] in
            guard let self else { throw CancellationError() }
            return try await connector(for: connection)
        }
        browsers[connection.id] = browser
        return browser
    }

    /// Frees the memory. The app keeps running for weeks after its window was closed.
    func forgetResults() { browsers = [:] }

    // MARK: - Changing them

    /// Adds a connection, or changes it.
    ///
    /// - Parameter key: Empty for none. Nil if the one in the keychain is still right.
    func save(_ connection: Connection, key: String?) async throws {
        var connection = connection
        if let key {
            // First the part that can go wrong.
            if !key.isEmpty || connection.hasKey {
                var keys = try await loadKeys()
                keys[connection.id] = key.isEmpty ? nil : key
                try await store(keys)
            }
            connection.hasKey = !key.isEmpty
        }
        if let index = all.firstIndex(where: { $0.id == connection.id }) { all[index] = connection } else { all.append(connection) }
        browsers[connection.id] = nil
        remember()
    }

    /// Removes a connection and its key. Wallpapers that came from it stay in the library.
    func remove(_ connection: Connection) async {
        all.removeAll { $0.id == connection.id }
        browsers[connection.id] = nil
        remember()
        guard connection.hasKey else { return }
        do {
            var keys = try await loadKeys()
            keys[connection.id] = nil
            try await store(keys)
        } catch {
            Logger.connectors.error("Can't remove a key: \(error)")
        }
    }

    private func loadKeys() async throws -> [UUID: String] {
        if let keys { return keys }
        let loaded = try await Self.inBackground(keychain.load)
        keys = loaded
        return loaded
    }

    private func store(_ new: [UUID: String]) async throws {
        try await Self.inBackground { [keychain] in try keychain.save(new) }
        keys = new
    }

    @concurrent
    private static func inBackground<Value: Sendable>(_ work: @Sendable () throws -> Value) async throws -> Value { try work() }

    // MARK: - Remembering

    private func remember() {
        do {
            defaults.set(String(decoding: try JSONEncoder().encode(all), as: UTF8.self), forKey: Self.key)
        } catch {
            Logger.connectors.error("Can't remember the connectors: \(error)")
        }
    }

    /// Leaves out what this version doesn't know. A later one may have added it.
    private static func read(_ text: String?) -> [Connection] {
        struct Entry: Decodable {
            let connection: Connection?
            init(from decoder: any Decoder) { connection = try? Connection(from: decoder) }
        }
        return text.flatMap { try? JSONDecoder().decode([Entry].self, from: Data($0.utf8)) }?.compactMap(\.connection) ?? []
    }
}
