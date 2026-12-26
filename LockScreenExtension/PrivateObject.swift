import Foundation
import OSLog

/// A value described like JSON, so that Apple's private types don't have to be copied.
nonisolated indirect enum Blueprint: Encodable {
    case object([String: Blueprint]), list([Blueprint])
    case text(String), number(Int), flag(Bool), url(URL), data(Data)

    /// How Swift stores a case of an enum, for example `none`.
    static func choice(_ name: String) -> Blueprint { .object([name: .object([:])]) }

    private struct Name: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .object(let entries):
            var container = encoder.container(keyedBy: Name.self)
            for (name, value) in entries { try container.encode(value, forKey: Name(name)) }
        case .list(let entries):
            var container = encoder.unkeyedContainer()
            for value in entries { try container.encode(value) }
        case .text(let value): try single(value, encoder)
        case .number(let value): try single(value, encoder)
        case .flag(let value): try single(value, encoder)
        case .url(let value): try single(value, encoder)
        case .data(let value): try single(value, encoder)
        }
    }

    private func single(_ value: some Encodable, _ encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

/// Creates one of macOS's private objects from a description.
///
/// Apple's own class reads the description and checks it. If a macOS update expects something else, the
/// result is nil, and the log says what is missing. Nothing is written into memory that isn't ours.
nonisolated enum PrivateObject {
    /// - Parameter entry: Where Apple's class looks for its content: the name of the type inside.
    static func make(_ name: String, entry: String, _ content: Blueprint) -> NSObject? {
        guard let type = NSClassFromString(name), let data = try? NSKeyedArchiver.archivedData(
            withRootObject: Carrier(entry: entry, content: content), requiringSecureCoding: true
        ), let reader = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        reader.setClass(type, forClassName: NSStringFromClass(Carrier.self))
        reader.decodingFailurePolicy = .setErrorAndReturn
        let object = reader.decodeObject(of: [type], forKey: NSKeyedArchiveRootObjectKey) as? NSObject
        if object == nil {
            Logger.lockScreen.error("""
                macOS refuses \(name, privacy: .public): \
                \(reader.error.map { String(describing: $0) } ?? "no reason given", privacy: .public)
                """)
        }
        return object
    }

    /// Writes the description under the entry where Apple's class looks for it.
    @objc(KineticWallCarrier)
    private final class Carrier: NSObject, NSSecureCoding {
        static let supportsSecureCoding = true
        let entry: String
        let content: Blueprint

        init(entry: String, content: Blueprint) {
            self.entry = entry
            self.content = content
        }

        required init?(coder: NSCoder) { nil }

        func encode(with coder: NSCoder) {
            try? (coder as? NSKeyedArchiver)?.encodeEncodable(content, forKey: entry)
        }
    }
}

nonisolated extension Logger {
    static let lockScreen = Logger(subsystem: Bundle.main.bundleIdentifier ?? "KineticWall", category: "lockscreen")
}
