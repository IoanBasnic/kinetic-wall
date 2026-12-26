import Foundation
import Security

/// Keeps the keys of the connectors in the user's keychain. They are in no file of the app.
///
/// All of them share one entry. After an update of the app, macOS asks for the user's password before it hands out an
/// entry, and that should happen only once.
nonisolated struct Keychain: Sendable {
    /// Can wait for the user, so never call it on the main thread.
    var load: @Sendable () throws -> [UUID: String]
    var save: @Sendable ([UUID: String]) throws -> Void

    /// - Parameter service: Names the entry.
    init(service: String = (Bundle.main.bundleIdentifier ?? AppInfo.name) + ".connectors") {
        // The newer keychain of macOS is only for apps with a developer account.
        let entry: @Sendable () -> [CFString: Any] = {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "keys"]
        }
        load = {
            var question = entry(), answer: CFTypeRef?
            question[kSecReturnData] = true
            let status = SecItemCopyMatching(question as CFDictionary, &answer)
            if status == errSecItemNotFound { return [:] }
            guard status == errSecSuccess, let data = answer as? Data else { throw Problem.locked(status) }
            return try JSONDecoder().decode([UUID: String].self, from: data)
        }
        save = { keys in
            guard !keys.isEmpty else {
                let status = SecItemDelete(entry() as CFDictionary)
                guard [errSecSuccess, errSecItemNotFound].contains(status) else { throw Problem.locked(status) }
                return
            }
            let data = try JSONEncoder().encode(keys)
            var status = SecItemUpdate(entry() as CFDictionary, [kSecValueData: data] as CFDictionary)
            if status == errSecItemNotFound {
                var new = entry()
                new[kSecValueData] = data
                new[kSecAttrLabel] = "\(AppInfo.name) connectors"
                status = SecItemAdd(new as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw Problem.locked(status) }
        }
    }

    init(load: @escaping @Sendable () throws -> [UUID: String], save: @escaping @Sendable ([UUID: String]) throws -> Void) {
        self.load = load
        self.save = save
    }

    enum Problem: LocalizedError, Equatable {
        case locked(OSStatus)

        var errorDescription: String? {
            guard case .locked(let status) = self else { return nil }
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "\(status)"
            return String(localized: "\(AppInfo.name) can’t get to your keys in the keychain. Try again, and allow it when macOS asks. (\(reason))")
        }
    }
}
