import Foundation
import Synchronization
import Testing
@testable import KineticWall

/// A keychain in memory. Counts how often it was opened.
nonisolated final class PretendKeychain: Sendable {
    private let state = Mutex<(keys: [UUID: String], loads: Int, isLocked: Bool)>(([:], 0, false))

    var keys: [UUID: String] { state.withLock { $0.keys } }
    var loads: Int { state.withLock { $0.loads } }
    func setLocked(_ isLocked: Bool) { state.withLock { $0.isLocked = isLocked } }

    var keychain: Keychain {
        Keychain { [self] in
            try state.withLock { state in
                state.loads += 1
                if state.isLocked { throw Keychain.Problem.locked(-128) }
                return state.keys
            }
        } save: { [self] keys in
            try state.withLock { state in
                if state.isLocked { throw Keychain.Problem.locked(-128) }
                state.keys = keys
            }
        }
    }
}
