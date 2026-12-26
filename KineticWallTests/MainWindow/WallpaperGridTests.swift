import Testing
@testable import KineticWall

@MainActor
struct WallpaperGridTests {
    private let wallpapers = (0..<100).map { Wallpaper.sample("\($0)") }

    private func upcoming(before: Range<Int>, visible: Range<Int>) -> [String] {
        WallpaperGrid.upcoming(in: wallpapers, before: before, visible: visible).map(\.title)
    }

    @Test func looksAheadInTheDirectionOfScrolling() {
        #expect(upcoming(before: 0..<9, visible: 3..<12) == (12..<42).map(String.init))
        #expect(upcoming(before: 50..<59, visible: 47..<56) == (17..<47).reversed().map(String.init), "The nearest first")
    }

    @Test func stopsAtBothEnds() {
        #expect(upcoming(before: 80..<89, visible: 85..<94) == (94..<100).map(String.init))
        #expect(upcoming(before: 9..<18, visible: 4..<13) == ["3", "2", "1", "0"])
        #expect(upcoming(before: 90..<99, visible: 95..<104).isEmpty)
    }

    /// Filtering can leave fewer wallpapers than the grid showed a moment ago.
    @Test func aShorterListIsNoProblem() {
        #expect(WallpaperGrid.upcoming(in: Array(wallpapers.prefix(3)), before: 0..<9, visible: 40..<49).isEmpty)
        #expect(WallpaperGrid.upcoming(in: [], before: 40..<49, visible: 0..<0).isEmpty)
    }
}
