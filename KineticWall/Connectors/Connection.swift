import Foundation

/// A source of wallpapers that the user has connected.
nonisolated struct Connection: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var service: Service
    /// Whether there is a key for it in the keychain. Without one, nobody has to ask for it.
    var hasKey = false
}

/// A service and what it needs to know, except for keys.
///
/// The names of the cases are stored. They must never change.
nonisolated enum Service: Codable, Hashable, Sendable {
    case nasa
    case pixabay
    case s3(S3Settings)
    case catalog(CatalogSettings)

    func connector(key: String, web: Web) -> any Connector {
        switch self {
        case .nasa: NASAConnector(web: web)
        case .pixabay: PixabayConnector(key: key, web: web)
        case .s3(let settings): S3Connector(settings: settings, secret: key, web: web)
        case .catalog(let settings): CatalogConnector(settings: settings, key: key, web: web)
        }
    }

    var kind: Kind {
        switch self {
        case .nasa: .nasa
        case .pixabay: .pixabay
        case .s3: .s3
        case .catalog: .catalog
        }
    }

    /// The kinds to choose from.
    enum Kind: CaseIterable, Identifiable {
        case nasa, pixabay, s3, catalog

        var id: Self { self }

        /// A service without anything filled in.
        var empty: Service {
            switch self {
            case .nasa: .nasa
            case .pixabay: .pixabay
            case .s3: .s3(S3Settings())
            case .catalog: .catalog(CatalogSettings())
            }
        }

        /// There is only one NASA, and nobody has two keys for Pixabay.
        var canExistTwice: Bool { self == .s3 || self == .catalog }
    }
}
