import Foundation
import Observation
import OSLog

/// Moves the playlists on the desktop on when it is time, and remembers where they are.
@Observable
final class PlaylistPlayer {
    /// Where the time comes from. Tests replace it.
    struct Clock {
        var now: () -> Date = { .now }
        /// Always the current one. `TimeZone.current` would keep the one from the start of the app.
        var timeZone: () -> TimeZone = { .autoupdatingCurrent }
        /// Returns when it is that time. This kind of clock keeps running while the Mac sleeps.
        var sleep: (Date) async throws -> Void = { date in
            let time = Duration.seconds(max(0, date.timeIntervalSinceNow))
            // A second more or less doesn't matter, and lets macOS wake up less often.
            try await Task.sleep(for: time, tolerance: .seconds(1), clock: .continuous)
        }
    }

    /// Where each playlist is, by its identifier.
    private(set) var positions: [UUID: PlaylistPosition] = [:]
    /// When the playlists on the desktop change next. Playlists that are resting have no time.
    private(set) var nextChanges: [UUID: Date] = [:]

    /// Called when a playlist may be due. Whoever is called should call `update`.
    @ObservationIgnored var mayBeDue: () -> Void = {}
    @ObservationIgnored private let clock: Clock
    @ObservationIgnored private var random: AnyRandom
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NotificationObserver] = []

    private static let positionsKey = "playlistPositions"

    init(
        clock: Clock = Clock(), random: any RandomNumberGenerator = SystemRandomNumberGenerator(),
        defaults: UserDefaults = .standard
    ) {
        self.clock = clock
        self.random = AnyRandom(source: random)
        self.defaults = defaults
        positions = Self.positions(in: defaults)
        observers = [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange].map {
            NotificationObserver($0, in: .default) { [weak self] in self?.mayBeDue() }
        }
    }

    isolated deinit { timer?.cancel() }

    /// Brings playlists up to date, and waits for the next change.
    ///
    /// - Parameters:
    ///   - plans: The playlists that are on a display now.
    ///   - isResting: Nothing changes by itself now. What is due then changes afterwards.
    func update(_ plans: [UUID: PlaylistPlan], isResting: Bool) {
        let now = clock.now(), timeZone = clock.timeZone(), before = positions
        for (id, plan) in plans {
            let last = positions[id]
            if isResting, let last, plan.contains(last) { continue }
            positions[id] = plan.position(at: now, after: last, in: timeZone, using: &random)
            if let new = positions[id], new.entry != last?.entry {
                Logger.playlists.notice("""
                    Playlist \(id, privacy: .private(mask: .hash)) shows entry \(new.index + 1) of \(new.count), \
                    next change \(plan.nextChange(after: new, at: now, in: timeZone)?.description ?? "never", privacy: .public)
                    """)
            }
        }
        if positions != before { store() }

        nextChanges = isResting ? [:] : plans.reduce(into: [:]) { next, plan in
            next[plan.key] = positions[plan.key].flatMap { plan.value.nextChange(after: $0, at: now, in: timeZone) }
        }
        wait(until: nextChanges.values.min())
    }

    /// Moves on to the next wallpaper now. Call `update` afterwards.
    func skip(_ plans: [UUID: PlaylistPlan]) {
        for (id, plan) in plans {
            positions[id] = plan.next(after: positions[id], at: clock.now(), using: &random)
        }
        store()
    }

    /// Forgets a playlist that was deleted.
    ///
    /// - Returns: Where it was.
    func forget(_ id: UUID) -> PlaylistPosition? {
        guard let last = positions.removeValue(forKey: id) else { return nil }
        nextChanges[id] = nil
        store()
        return last
    }

    private func wait(until date: Date?) {
        timer?.cancel()
        guard let date else { return timer = nil }
        timer = Task { [weak self, sleep = clock.sleep] in
            do { try await sleep(date) } catch { return }
            self?.mayBeDue()
        }
    }

    /// Lets tests bring a random source of their own type.
    private struct AnyRandom: RandomNumberGenerator {
        var source: any RandomNumberGenerator
        mutating func next() -> UInt64 { source.next() }
    }

    // MARK: - Remembering

    private static func positions(in defaults: UserDefaults) -> [UUID: PlaylistPosition] {
        guard let text = defaults.string(forKey: positionsKey),
              let stored = try? JSONDecoder().decode([String: PlaylistPosition].self, from: Data(text.utf8)) else { return [:] }
        return stored.reduce(into: [:]) { positions, entry in
            if let id = UUID(uuidString: entry.key) { positions[id] = entry.value }
        }
    }

    private func store() {
        let named = Dictionary(uniqueKeysWithValues: positions.map { ($0.uuidString, $1) })
        guard let data = try? JSONEncoder().encode(named) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.positionsKey)
    }
}
