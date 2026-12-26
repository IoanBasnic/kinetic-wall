import Foundation
import Testing
@testable import KineticWall

/// The same numbers in every run.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Plays a plan with a clock that only the test moves.
struct PlanRun {
    var plan: PlaylistPlan
    var now: Date
    var timeZone = TimeZone(identifier: "Europe/Bucharest")!
    var random = SeededRandom(state: 1)
    private(set) var position: PlaylistPosition?

    init(_ plan: PlaylistPlan, at now: Date, in zone: String = "Europe/Bucharest", seed: UInt64 = 1) {
        self.plan = plan
        self.now = now
        timeZone = TimeZone(identifier: zone)!
        random.state = seed
    }

    /// Asks where the playlist is, as the app does when a timer fires or the Mac wakes up.
    @discardableResult
    mutating func look() -> UUID? {
        position = plan.position(at: now, after: position, in: timeZone, using: &random)
        return position?.entry
    }

    @discardableResult
    mutating func look(after interval: TimeInterval) -> UUID? {
        now += interval
        return look()
    }

    mutating func skip() -> UUID? {
        position = plan.next(after: position, at: now, using: &random)
        return position?.entry
    }

    var nextChange: Date? { position.flatMap { plan.nextChange(after: $0, at: now, in: timeZone) } }

    /// Waits for the next change.
    @discardableResult
    mutating func lookAtNextChange() -> UUID? {
        if let nextChange { now = nextChange }
        return look()
    }
}

extension PlaylistPlan {
    /// A plan with entries for different wallpapers.
    static func every(_ minutes: Int, shuffled: Bool = false, count: Int) -> PlaylistPlan {
        PlaylistPlan(entries: (0..<count).map { _ in Entry(id: UUID(), wallpaper: UUID()) }, rule: .interval(minutes: minutes, isShuffled: shuffled))
    }

    /// A plan with entries that start at these times, such as "07:30".
    static func daily(_ starts: String...) -> PlaylistPlan {
        PlaylistPlan(entries: starts.map { start in
            let parts = start.split(separator: ":").compactMap { Int($0) }
            return Entry(id: UUID(), wallpaper: UUID(), start: parts[0] * 60 + parts[1])
        }, rule: .timeOfDay)
    }

    var ids: [UUID] { entries.map(\.id) }
}

/// A moment as the clock on the wall shows it. For an hour that exists twice, add the offset, such as "+0200".
func moment(_ text: String, in zone: String = "Europe/Bucharest") -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: zone)
    formatter.dateFormat = text.contains("+") || text.dropFirst(12).contains("-") ? "yyyy-MM-dd HH:mm Z" : "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
}

private let minute = 60.0, hour = 3600.0, day = 86400.0

struct IntervalTests {
    private let start = moment("2026-12-25 10:00")

    @Test func goesThroughTheListAndStartsOver() {
        var run = PlanRun(.every(30, count: 3), at: start)
        let ids = run.plan.ids
        #expect(run.look() == ids[0])
        #expect(run.nextChange == start + 30 * minute)
        #expect(run.look(after: 29 * minute) == ids[0])
        #expect(run.look(after: minute) == ids[1])
        #expect(run.look(after: 30 * minute) == ids[2])
        #expect(run.look(after: 30 * minute) == ids[0])
    }

    @Test func askingOftenChangesNothing() {
        var run = PlanRun(.every(30, shuffled: true, count: 5), at: start)
        run.look()
        let position = run.position
        for _ in 0..<100 { run.look(after: 17) }
        #expect(run.position == position, "Not even the time of the last change")
    }

    @Test func afterALongSleepItChangesOnceAndTheIntervalStartsAnew() {
        var run = PlanRun(.every(30, count: 5), at: start)
        let ids = run.plan.ids
        run.look()
        #expect(run.look(after: 9 * hour + 7 * minute) == ids[1], "Not eighteen changes at once")
        #expect(run.nextChange == run.now + 30 * minute)
        #expect(run.look(after: minute) == ids[1])
    }

    @Test func aShortSleepDoesNotDelayTheChange() {
        var run = PlanRun(.every(30, count: 2), at: start)
        run.look()
        #expect(run.look(after: 20 * minute) == run.plan.ids[0])
        #expect(run.nextChange == start + 30 * minute)
    }

    @Test func settingTheClockBackDoesNotStopThePlaylist() {
        var run = PlanRun(.every(30, count: 3), at: start)
        let ids = run.plan.ids
        run.look()
        #expect(run.look(after: -365 * day) == ids[0])
        #expect(run.nextChange == run.now + 30 * minute, "Not in a year")
        #expect(run.look(after: 30 * minute) == ids[1])
    }

    @Test func settingTheClockForwardChangesOnce() {
        var run = PlanRun(.every(30, count: 3), at: start)
        run.look()
        #expect(run.look(after: 365 * day) == run.plan.ids[1])
        #expect(run.nextChange == run.now + 30 * minute)
    }

    @Test(arguments: ["2026-03-29 02:50", "2026-10-25 03:50 +0300"])
    func daylightSavingDoesNotAffectIntervals(before: String) {
        var run = PlanRun(.every(30, count: 9), at: moment(before))
        run.look()
        for expected in run.plan.ids.dropFirst() {
            #expect(run.look(after: 29 * minute + 59) != expected)
            #expect(run.look(after: 1) == expected, "Half an hour is half an hour")
        }
    }

    @Test(arguments: [("2026-03-28 18:00", 23.0), ("2026-10-24 18:00", 25.0), ("2026-12-25 18:00", 24.0)])
    func everyDayMeansAtTheSameTimeOfDay(start: String, hours: Double) {
        var run = PlanRun(.every(24 * 60, count: 2), at: moment(start))
        run.look()
        #expect(run.nextChange == run.now + hours * hour)
    }

    @Test func anotherTimeZoneDoesNotAffectIntervals() {
        var run = PlanRun(.every(30, count: 2), at: start)
        run.look()
        run.timeZone = TimeZone(identifier: "America/New_York")!
        #expect(run.look(after: 29 * minute) == run.plan.ids[0])
        #expect(run.look(after: minute) == run.plan.ids[1])
    }

    @Test func movingOnByHandStartsTheIntervalAnew() {
        var run = PlanRun(.every(30, count: 3), at: start)
        let ids = run.plan.ids
        run.look()
        run.look(after: 20 * minute)
        #expect(run.skip() == ids[1])
        #expect(run.look(after: 29 * minute) == ids[1])
        #expect(run.look(after: minute) == ids[2])
    }

    // MARK: Changes to the playlist

    @Test func removingTheCurrentEntryShowsTheOneThatFollowed() {
        var run = PlanRun(.every(30, count: 4), at: start)
        let ids = run.plan.ids
        run.look()
        #expect(run.look(after: 30 * minute) == ids[1])
        run.plan = PlaylistPlan(entries: run.plan.entries.filter { $0.id != ids[1] }, rule: run.plan.rule)
        #expect(run.look(after: minute) == ids[2])
        #expect(run.look(after: 30 * minute) == ids[3])
    }

    @Test func removingTheLastEntryStartsOver() {
        var run = PlanRun(.every(30, count: 2), at: start)
        let ids = run.plan.ids
        run.look()
        run.look(after: 30 * minute)
        run.plan = PlaylistPlan(entries: [run.plan.entries[0]], rule: run.plan.rule)
        #expect(run.look() == ids[0])
        #expect(run.nextChange == nil, "A single wallpaper never changes")
        #expect(run.look(after: day) == ids[0])
    }

    @Test func movingEntriesKeepsTheCurrentOne() {
        var run = PlanRun(.every(30, count: 4), at: start)
        let ids = run.plan.ids
        run.look()
        run.look(after: 30 * minute)
        // The current entry moves to the end.
        let e = run.plan.entries
        run.plan = PlaylistPlan(entries: [e[0], e[2], e[3], e[1]], rule: run.plan.rule)
        #expect(run.look(after: minute) == ids[1])
        #expect(run.look(after: 29 * minute) == ids[0], "The end, so it starts over")
    }

    @Test func aShorterIntervalAppliesAtOnce() {
        var run = PlanRun(.every(60, count: 2), at: start)
        run.look()
        run.look(after: 20 * minute)
        run.plan = PlaylistPlan(entries: run.plan.entries, rule: .interval(minutes: 15, isShuffled: false))
        #expect(run.look() == run.plan.ids[1])
    }

    @Test func anEmptyPlaylistShowsNothingUntilSomethingIsAdded() {
        var run = PlanRun(.every(30, count: 0), at: start)
        #expect(run.look() == nil)
        #expect(run.nextChange == nil)
        #expect(run.skip() == nil)
        run.plan = .every(30, count: 2)
        #expect(run.look(after: minute) == run.plan.ids[0])
        run.plan = .every(30, count: 0)
        #expect(run.look() == nil)
    }
}

struct ShuffleTests {
    private let start = moment("2026-12-25 10:00")

    @Test(arguments: [2, 3, 5, 12], [1, 2, 3, 4, 5] as [UInt64])
    func nothingRepeatsImmediatelyAndEverythingHasItsTurn(count: Int, seed: UInt64) {
        var run = PlanRun(.every(5, shuffled: true, count: count), at: start, seed: seed)
        var shown = [run.look()!]
        for _ in 0..<count * 40 { shown.append(run.lookAtNextChange()!) }

        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 != $1 })
        // A round has all others. The one before it counts for both rounds.
        for round in 0..<40 {
            let first = round * (count - 1)
            #expect(Set(shown[first..<first + count]).count == count, "Round \(round)")
        }
    }

    @Test func theOrderIsDifferentInEachRound() {
        var run = PlanRun(.every(5, shuffled: true, count: 6), at: start)
        run.look()
        let rounds = (0..<20).map { _ in (0..<5).map { _ in run.lookAtNextChange()! } }
        #expect(Set(rounds).count > 15)
    }

    @Test func theFirstOneIsRandomAsWell() {
        let plan = PlaylistPlan.every(5, shuffled: true, count: 6)
        let first = (1...60).map { seed in
            var run = PlanRun(plan, at: start, seed: UInt64(seed))
            return run.look()
        }
        #expect(Set(first).count == 6)
    }

    /// The same wallpaper can be in a playlist twice.
    @Test func theSameWallpaperDoesNotFollowItself() {
        let wallpapers = [UUID(), UUID(), UUID()]
        let entries = [0, 0, 0, 1, 2].map { PlaylistPlan.Entry(id: UUID(), wallpaper: wallpapers[$0]) }
        var run = PlanRun(PlaylistPlan(entries: entries, rule: .interval(minutes: 5, isShuffled: true)), at: start)
        run.look()
        for _ in 0..<200 {
            let before = run.position!.wallpaper
            run.lookAtNextChange()
            #expect(run.position!.wallpaper != before)
        }
    }

    @Test func aPlaylistWithOnlyOneWallpaperStillWorks() {
        let same = UUID(), entries = (0..<3).map { _ in PlaylistPlan.Entry(id: UUID(), wallpaper: same) }
        var run = PlanRun(PlaylistPlan(entries: entries, rule: .interval(minutes: 5, isShuffled: true)), at: start)
        for _ in 0..<10 { #expect(run.lookAtNextChange() != nil) }
    }

    @Test func aNewEntryHasItsTurnInTheSameRound() {
        var run = PlanRun(.every(5, shuffled: true, count: 5), at: start)
        run.look()
        run.lookAtNextChange()
        let new = PlaylistPlan.Entry(id: UUID(), wallpaper: UUID())
        run.plan = PlaylistPlan(entries: run.plan.entries + [new], rule: run.plan.rule)
        let rest = (0..<4).map { _ in run.lookAtNextChange()! }
        #expect(rest.contains(new.id))
        #expect(Set(rest).count == 4)
    }

    @Test func turningShuffleOffContinuesInOrder() {
        var run = PlanRun(.every(5, shuffled: true, count: 5), at: start)
        run.look()
        run.lookAtNextChange()
        let index = run.position!.index
        run.plan = PlaylistPlan(entries: run.plan.entries, rule: .interval(minutes: 5, isShuffled: false))
        #expect(run.lookAtNextChange() == run.plan.ids[(index + 1) % 5])
    }
}

struct TimeOfDayTests {
    @Test func everyEntryStaysUntilTheNextOneStarts() {
        var run = PlanRun(.daily("07:00", "13:30", "20:00"), at: moment("2026-12-25 09:00"))
        let ids = run.plan.ids
        #expect(run.look() == ids[0])
        #expect(run.nextChange == moment("2026-12-25 13:30"))
        #expect(run.lookAtNextChange() == ids[1])
        #expect(run.lookAtNextChange() == ids[2])
        #expect(run.nextChange == moment("2026-12-26 07:00"))
        run.now = moment("2026-12-26 02:00")
        #expect(run.look() == ids[2], "The evening lasts past midnight")
        #expect(run.lookAtNextChange() == ids[0])
    }

    @Test func theOrderInTheListDoesNotMatter() {
        let plan = PlaylistPlan.daily("20:00", "07:00")
        #expect(plan.entries.map(\.start) == [7 * 60, 20 * 60])
    }

    @Test func afterSleepTheRightOneIsShownAtOnce() {
        var run = PlanRun(.daily("07:00", "12:00", "18:00", "22:00"), at: moment("2026-12-25 23:00"))
        let ids = run.plan.ids
        #expect(run.look() == ids[3])
        run.now = moment("2026-12-28 13:10")
        #expect(run.look() == ids[1])
        #expect(run.nextChange == moment("2026-12-28 18:00"))
    }

    @Test func movingOnByHandLastsUntilTheNextStart() {
        var run = PlanRun(.daily("07:00", "13:00", "20:00"), at: moment("2026-12-25 09:00"))
        let ids = run.plan.ids
        run.look()
        #expect(run.skip() == ids[1])
        #expect(run.look(after: hour) == ids[1])
        #expect(run.skip() == ids[2])
        #expect(run.look(after: hour) == ids[2])
        #expect(run.lookAtNextChange() == ids[1], "At 13:00 the schedule applies again")
    }

    @Test func aDayLaterTheScheduleAppliesAgainEvenIfTheSameEntryIsDue() {
        var run = PlanRun(.daily("07:00", "20:00"), at: moment("2026-12-25 09:00"))
        let ids = run.plan.ids
        run.look()
        #expect(run.skip() == ids[1])
        run.now = moment("2026-12-26 09:00")
        #expect(run.look() == ids[0])
    }

    @Test func aFlightToAnotherTimeZoneShowsWhatIsDueThere() {
        var run = PlanRun(.daily("06:00", "18:00"), at: moment("2026-12-25 20:00"))
        let ids = run.plan.ids
        #expect(run.look() == ids[1])
        run.timeZone = TimeZone(identifier: "America/New_York")!
        #expect(run.look() == ids[0], "It is 13:00 there")
        #expect(run.nextChange == moment("2026-12-25 18:00", in: "America/New_York"))
        run.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        #expect(run.look() == ids[1], "It is 3:00 there")
    }

    @Test func changingAStartAppliesAtOnce() {
        var run = PlanRun(.daily("07:00", "20:00"), at: moment("2026-12-25 12:00"))
        #expect(run.look() == run.plan.ids[0])
        var evening = run.plan.entries[1]
        evening.start = 11 * 60
        run.plan = PlaylistPlan(entries: [run.plan.entries[0], evening], rule: .timeOfDay)
        #expect(run.look() == evening.id)
    }

    @Test func twoEntriesWithTheSameStartDoNotFight() {
        var run = PlanRun(.daily("07:00", "12:00", "12:00"), at: moment("2026-12-25 13:00"))
        let ids = run.plan.ids
        #expect(run.look() == ids[2])
        #expect(run.look(after: minute) == ids[2])
        #expect(run.lookAtNextChange() == ids[0])
        #expect(run.lookAtNextChange() == ids[2])
    }

    @Test func aSingleEntryIsAlwaysShown() {
        var run = PlanRun(.daily("23:59"), at: moment("2026-12-25 00:00"))
        #expect(run.look() == run.plan.ids[0])
        #expect(run.nextChange == nil)
    }

    // MARK: Daylight saving

    /// On 29 March 2026 clocks in Bucharest go from 2:59 to 4:00.
    @Test func inSpringAStartThatDoesNotExistComesWithTheNextHour() {
        var run = PlanRun(.daily("01:00", "03:30", "05:00"), at: moment("2026-03-29 01:30"))
        let ids = run.plan.ids
        #expect(run.look() == ids[0])
        #expect(run.nextChange == moment("2026-03-29 04:00"))
        #expect(run.nextChange == run.now + 1.5 * hour)
        #expect(run.lookAtNextChange() == ids[1])
        #expect(run.lookAtNextChange() == ids[2])
        #expect(run.now == moment("2026-03-29 05:00"))
        run.lookAtNextChange()
        #expect(run.lookAtNextChange() == ids[1])
        #expect(run.now == moment("2026-03-30 03:30"), "The day after is normal again")
    }

    /// On 25 October 2026 clocks in Bucharest go from 3:59 back to 3:00.
    @Test func inAutumnNothingIsShownTwice() {
        var run = PlanRun(.daily("01:00", "03:30", "05:00"), at: moment("2026-10-25 02:00"))
        let ids = run.plan.ids
        #expect(run.look() == ids[0])
        #expect(run.nextChange == moment("2026-10-25 03:30 +0300"), "The first 3:30")
        #expect(run.lookAtNextChange() == ids[1])
        run.now = moment("2026-10-25 03:10 +0200")
        #expect(run.look() == ids[1], "The clock shows 3:10 again, but the wallpaper doesn't go back")
        run.now = moment("2026-10-25 03:30 +0200")
        #expect(run.look() == ids[1])
        #expect(run.nextChange == moment("2026-10-25 05:00"))
        #expect(run.lookAtNextChange() == ids[2])
    }

    /// Santiago, Cairo and Beirut change their clocks at midnight, Lord Howe Island by only half an hour.
    /// Almaty did not go back after 1 March 2024. Tokyo never changes.
    private static let zones = [
        "Europe/Bucharest", "America/New_York", "America/Santiago", "Africa/Cairo", "Asia/Beirut",
        "Australia/Lord_Howe", "Pacific/Chatham", "Asia/Almaty", "Asia/Tokyo",
    ]
    private static let starts = PlaylistPlan.daily("00:00", "00:30", "02:10", "03:40", "12:00", "23:50")

    /// Looks every five minutes, and compares with a simple rule: what counts is the latest time that the
    /// clock on the wall has shown so far. The rule doesn't know when clocks change.
    private func compare(_ zone: String, from start: Date, to end: Date) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        var run = PlanRun(Self.starts, at: start, in: zone), latest = -Double.infinity, announced: Date?
        while run.now < end {
            latest = max(latest, run.now.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: run.now)))
            let minutes = Int(latest.truncatingRemainder(dividingBy: day)) / 60
            let expected = run.plan.entries.last { $0.start <= minutes } ?? run.plan.entries.last
            let before = run.position?.entry
            try #require(run.look() == expected?.id, "At \(run.now)")
            if let announced {
                try #require((run.position?.entry != before) == (announced <= run.now), "The change is announced, at \(run.now)")
            }
            announced = run.nextChange
            run.now += 5 * minute
        }
    }

    @Test(arguments: zones)
    func anOrdinaryWeekFollowsTheClockOnTheWall(zone: String) throws {
        try compare(zone, from: moment("2026-06-10 00:00", in: zone), to: moment("2026-06-17 00:00", in: zone))
    }

    @Test(arguments: zones.dropLast())
    func everyClockChangeOfThreeYearsFollowsTheClockOnTheWall(zone: String) throws {
        var change = moment("2024-01-01 00:00", in: zone), changes = 0
        while let next = TimeZone(identifier: zone)?.nextDaylightSavingTimeTransition(after: change), next < moment("2027-01-01 00:00") {
            change = next
            changes += 1
            try compare(zone, from: change - day - hour, to: change + day + hour)
        }
        #expect(changes == (zone == "Asia/Almaty" ? 1 : 6))
    }

    /// Samoa skipped 30 December 2011 completely.
    @Test func evenAMissingDayIsNoProblem() {
        let zone = "Pacific/Apia"
        var run = PlanRun(.daily("08:00", "20:00"), at: moment("2011-12-29 21:00", in: zone), in: zone)
        let ids = run.plan.ids
        #expect(run.look() == ids[1])
        run.now = moment("2011-12-31 07:00", in: zone)
        #expect(run.look() == ids[1])
        #expect(run.nextChange == moment("2011-12-31 08:00", in: zone))
        #expect(run.lookAtNextChange() == ids[0])
        #expect(run.lookAtNextChange() == ids[1])
    }
}
