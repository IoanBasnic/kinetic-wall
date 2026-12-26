import Foundation
import SwiftData

/// Wallpapers that follow each other on the desktop.
///
/// Like in `Wallpaper`, choices are stored as text, so that a later version can't make them unreadable.
@Model
final class Playlist {
    @Attribute(.unique) var id: UUID
    var name: String
    /// Its place in the list of playlists.
    var position: Int
    var isShuffled: Bool

    private var ruleName: String
    private var minutes: Int
    private var moodName: String?
    /// The entries as JSON. A relationship would lose their order.
    private var storedEntries: Data

    init(name: String, position: Int, mood: Mood? = nil) {
        id = UUID()
        self.name = name
        self.position = position
        isShuffled = false
        ruleName = Self.intervalName
        minutes = 30
        moodName = mood?.rawValue
        storedEntries = Data("[]".utf8)
    }

    fileprivate static let intervalName = "interval"
    fileprivate static let timeOfDayName = "timeOfDay"
}

extension Playlist {
    /// A wallpaper in a playlist. The same one can appear several times.
    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let wallpaper: UUID
        /// When it appears, in minutes after midnight. Only used by `ChangeRule.timeOfDay`.
        var start: Int?

        init(id: UUID = UUID(), wallpaper: UUID, start: Int? = nil) {
            self.id = id
            self.wallpaper = wallpaper
            self.start = start
        }
    }

    /// When the next wallpaper appears.
    enum ChangeRule: Hashable {
        case interval(minutes: Int)
        case timeOfDay
    }

    var entries: [Entry] {
        get { (try? JSONDecoder().decode([Entry].self, from: storedEntries)) ?? [] }
        set { if let data = try? JSONEncoder().encode(newValue) { storedEntries = data } }
    }

    /// Set for a playlist that contains every wallpaper with this mood. Its entries are not used then.
    var mood: Mood? {
        get { moodName.flatMap(Mood.init) }
        set {
            moodName = newValue?.rawValue
            // Which wallpapers there are changes by itself, so none can have a time of its own.
            if newValue != nil, rule == .timeOfDay { rule = .interval(minutes: minutes) }
        }
    }

    var rule: ChangeRule {
        get { ruleName == Self.timeOfDayName ? .timeOfDay : .interval(minutes: max(minutes, 1)) }
        set {
            switch newValue {
            case .interval(let minutes):
                ruleName = Self.intervalName
                self.minutes = minutes
            case .timeOfDay:
                ruleName = Self.timeOfDayName
                giveStarts()
            }
        }
    }

    // MARK: - Editing

    func add(_ wallpapers: [Wallpaper]) {
        entries += wallpapers.map { Entry(wallpaper: $0.id) }
        if rule == .timeOfDay { giveStarts() }
    }

    func remove(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
    }

    func setStart(_ start: Int, of entry: Entry) {
        entries = entries.map { old in
            guard old.id == entry.id else { return old }
            var new = old
            new.start = start
            return new
        }
    }

    func sortByStart() {
        let sorted = entries.sorted { ($0.start ?? 0, $0.id.uuidString) < ($1.start ?? 0, $1.id.uuidString) }
        if sorted != entries { entries = sorted }
    }

    /// Gives every entry a time. The first ones are spread over the day, later ones follow an hour after the last.
    private func giveStarts() {
        let day = 24 * 60, morning = 7 * 60
        var new = entries
        if new.allSatisfy({ $0.start == nil }) {
            for index in new.indices {
                // In steps of five minutes, which are easier to read.
                new[index].start = (morning + index * day / new.count / 5 * 5) % day
            }
        } else {
            for index in new.indices where new[index].start == nil {
                new[index].start = ((new.compactMap(\.start).max() ?? morning) + 60) % day
            }
        }
        if new != entries { entries = new }
        sortByStart()
    }
}
