import Foundation
import Testing
@testable import KineticWall

@MainActor
struct LibraryFilterTests {
    private let wallpapers: [Wallpaper] = [
        .sample("Ocean at dusk", creator: "Ana", style: .nature, color: .blue, mood: .calm, width: 3840, height: 2160),
        .sample("City lights", creator: "Ben", style: .city, color: .orange, mood: .energetic),
        .sample("Océan profond", creator: "Ana", style: .nature, color: .teal, mood: .dreamy, width: 2560, height: 1440),
        .sample("Blue nebula", creator: "Cy", style: .space, color: .blue, mood: .dreamy, width: 2160, height: 3840),
        .sample("Untitled"),
    ]

    private func titles(_ change: (inout LibraryFilter) -> Void) -> [String] {
        var filter = LibraryFilter()
        change(&filter)
        return filter.apply(to: wallpapers).map(\.title)
    }

    @Test func withoutConditionsEverythingIsShown() {
        #expect(titles { _ in }.count == 5)
        #expect(LibraryFilter().isEmpty)
        #expect(titles { $0.text = "   " }.count == 5)
    }

    @Test func textIgnoresCaseAndAccentsAndTheOrderOfWords() {
        #expect(titles { $0.text = "OCEAN" } == ["Ocean at dusk", "Océan profond"])
        #expect(titles { $0.text = "dusk oce" } == ["Ocean at dusk"])
        #expect(titles { $0.text = "ana prof" } == ["Océan profond"], "The creator counts as well")
        #expect(titles { $0.text = "nothing like this" }.isEmpty)
    }

    @Test func eachTraitNarrowsTheResult() {
        #expect(titles { $0.style = .nature } == ["Ocean at dusk", "Océan profond"])
        #expect(titles { $0.color = .blue } == ["Ocean at dusk", "Blue nebula", "Untitled"])
        #expect(titles { $0.mood = .dreamy } == ["Océan profond", "Blue nebula"])
        #expect(titles { $0.creator = "Ana" } == ["Ocean at dusk", "Océan profond"])
        #expect(titles { $0.resolution = .atLeast4K } == ["Ocean at dusk", "Blue nebula"], "Upright 4K counts as 4K")
        #expect(titles { $0.resolution = .around1440p } == ["Océan profond"])
        #expect(titles { $0.resolution = .upTo1080p } == ["City lights", "Untitled"])
    }

    @Test func allConditionsHaveToBeMet() {
        #expect(titles { $0.color = .blue; $0.mood = .dreamy } == ["Blue nebula"])
        #expect(titles { $0.text = "ocean"; $0.creator = "Ana"; $0.style = .nature; $0.color = .blue; $0.mood = .calm; $0.resolution = .atLeast4K } == ["Ocean at dusk"])
        #expect(titles { $0.text = "ocean"; $0.color = .orange }.isEmpty)
    }

    @Test func knowsWhetherTraitsAreSet() {
        var filter = LibraryFilter(text: "ocean")
        #expect(!filter.hasTraits && !filter.isEmpty)
        filter.mood = .calm
        #expect(filter.hasTraits)
    }

    /// Runs on every key press, so it has to stay well below the time of one frame.
    @Test func aThousandWallpapersAreSearchedQuickly() {
        let many = (0..<1000).map { Wallpaper.sample("Wallpaper number \($0)", creator: "Creator \($0 % 20)", color: ColorFamily.allCases[$0 % 12]) }
        let filter = LibraryFilter(text: "number 97", color: .blue, creator: "Creator 17")
        #expect(filter.apply(to: many).count == 4, "Numbers 197, 497, 797 and 977")
        for filter in [filter, LibraryFilter(text: "creator 9")] {
            // On a busy Mac, most tries are slowed down by something else.
            let isFast = (0..<100).contains { _ in ContinuousClock().measure { _ = filter.apply(to: many) } < .milliseconds(16) }
            #expect(isFast)
        }
    }
}
