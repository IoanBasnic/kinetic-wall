import Foundation
import Testing
@testable import KineticWall

struct PerDisplayTests {
    private let a = DisplayID(rawValue: "A"), b = DisplayID(rawValue: "B"), c = DisplayID(rawValue: "C")

    /// What each of the displays gets.
    private func values(_ choice: PerDisplay<String>) -> [String?] { [a, b, c].map { choice[$0] } }

    @Test func displaysWithoutTheirOwnValueShareOne() {
        #expect(values(PerDisplay()) == [nil, nil, nil])
        #expect(values(PerDisplay(shared: "x", own: [b: "y"])) == ["x", "y", "x"])
        #expect(values(PerDisplay(own: [b: "y"])) == [nil, "y", nil])
    }

    @Test func settingAllReplacesOnlyWhatConnectedDisplaysHave() {
        var choice = PerDisplay(shared: "x", own: [a: "y", c: "z"])
        choice.set("new", onAll: [a, b])
        #expect(values(choice) == ["new", "new", "z"], "C is away and keeps its own")
    }

    @Test func settingOneMakesTheConnectedDisplaysIndependent() {
        var choice = PerDisplay(shared: "x")
        choice.set("y", on: a, among: [a, b])
        #expect(values(choice) == ["y", "x", "x"])

        // B is away when the user changes the wallpaper on what is left.
        choice.set("new", onAll: [a])
        #expect(choice[a] == "new" && choice[b] == "x")
    }

    @Test func settingOneWorksWithoutASharedValue() {
        var choice = PerDisplay<String>()
        choice.set("y", on: b, among: [a, b])
        #expect(values(choice) == [nil, "y", nil])
    }

    @Test func updatingChangesOnlyWhatConnectedDisplaysHave() {
        var mirrored = PerDisplay(shared: "x")
        mirrored.update([a, b]) { $0 + "+" }
        #expect(values(mirrored) == ["x+", "x+", "x+"])

        var different = PerDisplay(shared: "x", own: [a: "y", b: "z", c: "w"])
        different.update([a, b]) { $0 + "+" }
        #expect(values(different) == ["y+", "z+", "w"])
        #expect(different.shared == "x", "No connected display uses it")
    }

    @Test func removingFallsBackToTheSharedValue() {
        var choice = PerDisplay(shared: "x", own: [a: "y", b: "z"])
        choice.remove { $0 == "y" }
        #expect(values(choice) == ["x", "z", "x"])
        choice.remove { $0 == "x" }
        #expect(values(choice) == [nil, "z", nil])
    }

    @Test func valuesWithoutACounterpartFallBackAsWell() {
        let numbers = PerDisplay(shared: "1", own: [a: "2", b: "many"]).compactMap { Int($0) }
        #expect(numbers == PerDisplay(shared: 1, own: [a: 2]))
        #expect(numbers[b] == 1)
    }

    /// The settings of an installed app have to stay readable.
    @Test func theStoredFormatIsStable() throws {
        let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-00000000000A"))
        let choice = PerDisplay(shared: id, own: [b: id])
        let stored = #"{"own":{"B":"00000000-0000-0000-0000-00000000000A"},"shared":"00000000-0000-0000-0000-00000000000A"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(choice), as: UTF8.self) == stored)
        #expect(try JSONDecoder().decode(PerDisplay<UUID>.self, from: Data(stored.utf8)) == choice)
    }
}
