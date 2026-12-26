import Foundation

/// A playlist as the scheduler sees it: what there is to show, and when to change.
nonisolated struct PlaylistPlan: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let id: UUID
        let wallpaper: UUID
        /// When it appears, in minutes after midnight. Only used by `Rule.timeOfDay`.
        var start = 0
    }

    enum Rule: Equatable, Sendable {
        case interval(minutes: Int, isShuffled: Bool)
        /// Each entry stays from its start until the start of the next one.
        case timeOfDay
    }

    let entries: [Entry]
    let rule: Rule

    init(entries: [Entry], rule: Rule) {
        // By time of day, "next" means later, wherever the entry is in the list.
        self.entries = rule == .timeOfDay ? entries.sorted { $0.start < $1.start } : entries
        self.rule = rule
    }
}

/// Where a playlist is. Stored, so that it continues after a restart.
nonisolated struct PlaylistPosition: Codable, Equatable, Sendable {
    var entry: UUID
    var wallpaper: UUID
    /// The place of the entry. Finds the one that follows if the entry is removed meanwhile.
    var index: Int
    var changedAt: Date
    /// With shuffle: the entries that have had their turn in this round.
    var played: [UUID] = []
    /// By time of day: the entry whose time it is. The user may have moved on to another one.
    var due: UUID?
    /// How many entries the playlist has.
    var count = 0
}

/// Decides what a playlist shows. Pure logic: time, time zone and chance come from outside.
nonisolated extension PlaylistPlan {
    /// Where the playlist is at `now`.
    ///
    /// Can be asked at any time and any number of times: after waking up, after a change of the clock or
    /// the time zone, or just to be sure. However much time has passed, it changes at most once.
    func position(
        at now: Date, after last: PlaylistPosition?, in timeZone: TimeZone, using random: inout some RandomNumberGenerator
    ) -> PlaylistPosition? {
        switch rule {
        case .interval:
            // Its entry may be new, or have been removed or moved.
            guard var last, let index = index(of: last) else { return next(after: last, at: now, using: &random) }
            last.index = index
            last.count = entries.count
            // Someone set the clock back. Otherwise the change would be due too late, maybe by years.
            last.changedAt = min(last.changedAt, now)
            return now < end(of: last, in: timeZone) ? last : next(after: last, at: now, using: &random)

        case .timeOfDay:
            guard let (entry, start) = starts(around: now, in: timeZone).last(where: { $0.date <= now }) else { return nil }
            if var last, let index = index(of: last), last.due == entry.id, last.changedAt >= start {
                last.index = index
                last.count = entries.count
                return last
            }
            return position(of: entry, at: now, due: entry.id)
        }
    }

    /// Moves on to the next entry, whether it is time or not.
    func next(
        after last: PlaylistPosition?, at now: Date, using random: inout some RandomNumberGenerator
    ) -> PlaylistPosition? {
        guard !entries.isEmpty else { return nil }
        if case .interval(_, isShuffled: true) = rule { return shuffled(after: last, at: now, using: &random) }
        // If the entry is gone, the one that followed it has taken its place.
        let index = last.map { last in index(of: last).map { $0 + 1 } ?? last.index } ?? 0
        return position(of: entries[index % entries.count], at: now, due: last?.due)
    }

    /// Whether the wallpaper at `position` is still part of the playlist.
    func contains(_ position: PlaylistPosition) -> Bool { index(of: position) != nil }

    /// When the wallpaper changes after `position`, or nil if it never does.
    func nextChange(after position: PlaylistPosition, at now: Date, in timeZone: TimeZone) -> Date? {
        guard entries.count > 1 else { return nil }
        switch rule {
        case .interval: return end(of: position, in: timeZone)
        case .timeOfDay: return starts(around: now, in: timeZone).first { $0.date > now }?.date
        }
    }

    // MARK: - Interval

    private func end(of position: PlaylistPosition, in timeZone: TimeZone) -> Date {
        guard case .interval(let minutes, _) = rule else { return .distantFuture }
        let day = 24 * 60
        // Whole days end at the same time of day, even if the clock changes in between.
        if minutes % day == 0,
           let end = calendar(in: timeZone).date(byAdding: .day, value: minutes / day, to: position.changedAt) {
            return end
        }
        return position.changedAt.addingTimeInterval(Double(minutes) * 60)
    }

    /// Every entry has its turn before one comes back, and no wallpaper follows itself.
    private func shuffled(
        after last: PlaylistPosition?, at now: Date, using random: inout some RandomNumberGenerator
    ) -> PlaylistPosition? {
        guard let last else { return entries.randomElement(using: &random).map { position(of: $0, at: now) } }
        var played = Set(last.played).union([last.entry]).intersection(entries.map(\.id))
        func candidates() -> [Entry] { entries.filter { !played.contains($0.id) && $0.wallpaper != last.wallpaper } }
        if candidates().isEmpty { played = [last.entry] }
        guard let entry = (candidates().randomElement(using: &random) ?? entries.first) else { return nil }
        return position(of: entry, at: now, played: entries.map(\.id).filter(played.contains))
    }

    // MARK: - Time of day

    /// When the entries start yesterday, today and tomorrow, in order. If several start at the same moment,
    /// the last one of them wins.
    private func starts(around now: Date, in timeZone: TimeZone) -> [(entry: Entry, date: Date)] {
        let day = 86_400.0
        let today = ((now.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: now))) / day).rounded(.down) * day
        return [today - day, today, today + day].flatMap { midnight in
            entries.map { ($0, timeZone.firstMoment(showing: midnight + Double($0.start) * 60)) }
        }
    }

    // MARK: - Helpers

    private func index(of position: PlaylistPosition) -> Int? {
        entries.firstIndex { $0.id == position.entry && $0.wallpaper == position.wallpaper }
    }

    private func position(of entry: Entry, at now: Date, played: [UUID] = [], due: UUID? = nil) -> PlaylistPosition {
        PlaylistPosition(
            entry: entry.id, wallpaper: entry.wallpaper, index: entries.firstIndex { $0.id == entry.id } ?? 0,
            changedAt: now, played: played, due: due, count: entries.count
        )
    }

    private func calendar(in timeZone: TimeZone) -> Calendar {
        // The user's own calendar may count years differently, but hours are the same everywhere.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

nonisolated extension TimeZone {
    /// The first moment when a clock in this time zone shows a certain time, or a later one.
    ///
    /// On the day the clock changes, a time may not exist or exist twice. So this gives the end of the gap, or
    /// the first of both. `Calendar` does the same, except where the clock changes by half an hour: there it
    /// gives the next day.
    ///
    /// - Parameter clock: The date and time on the clock, in seconds since the start of 1970 on that clock.
    func firstMoment(showing clock: TimeInterval) -> Date {
        // No place is more than 14 hours away from UTC, and clocks don't change twice within two days.
        let before = Date(timeIntervalSince1970: clock - 86_400), after = Date(timeIntervalSince1970: clock + 86_400)
        let early = Date(timeIntervalSince1970: clock - Double(secondsFromGMT(for: before)))
        let late = Date(timeIntervalSince1970: clock - Double(secondsFromGMT(for: after)))
        guard early != late, let change = nextDaylightSavingTimeTransition(after: before) else { return early }
        return early < change ? early : max(late, change)
    }
}
