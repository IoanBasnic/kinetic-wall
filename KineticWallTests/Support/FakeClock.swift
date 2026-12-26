import Foundation
@testable import KineticWall

/// A clock that only the test moves. Whoever waits for a time continues when the clock reaches it.
@MainActor
final class FakeClock {
    private(set) var now: Date
    var timeZone: TimeZone
    private var waiting: [UUID: (date: Date, continuation: CheckedContinuation<Void, Never>)] = [:]

    init(_ now: Date = moment("2026-12-25 10:00"), in zone: String = "Europe/Bucharest") {
        self.now = now
        timeZone = TimeZone(identifier: zone) ?? .gmt
    }

    /// For the player.
    var clock: PlaylistPlayer.Clock {
        PlaylistPlayer.Clock(now: { self.now }, timeZone: { self.timeZone }, sleep: { try await self.sleep(until: $0) })
    }

    /// Lets time pass while the Mac is awake.
    func pass(minutes: Double) {
        now += minutes * 60
        for (id, wait) in waiting where wait.date <= now {
            waiting[id] = nil
            wait.continuation.resume()
        }
    }

    /// Lets time pass without anybody noticing: the Mac sleeps, or the user changes the clock.
    func jump(to date: Date) { now = date }

    private func sleep(until date: Date) async throws {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled || date <= now {
                    continuation.resume()
                } else {
                    waiting[id] = (date, continuation)
                }
            }
        } onCancel: {
            Task { @MainActor in self.waiting.removeValue(forKey: id)?.continuation.resume() }
        }
        try Task.checkCancellation()
    }
}
