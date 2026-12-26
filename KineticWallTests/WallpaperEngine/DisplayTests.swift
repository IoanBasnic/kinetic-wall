import AppKit
import Testing
@testable import KineticWall

@MainActor
struct DisplayTests {
    private let left = CGRect(x: 0, y: 0, width: 100, height: 50)
    private let right = CGRect(x: 100, y: 0, width: 100, height: 50)

    @Test func usesTheUUIDAsIdentifier() {
        let displays = Display.identify([(1, "A", "Built-in", left, left), (2, "B", "Studio", right, right)])
        #expect(displays == [
            Display(id: DisplayID(rawValue: "A"), name: "Built-in", frame: left, usableFrame: left),
            Display(id: DisplayID(rawValue: "B"), name: "Studio", frame: right, usableFrame: right),
        ])
    }

    @Test func displaysWithTheSameUUIDStaySeparate() {
        let displays = Display.identify([(1, "A", "", left, left), (2, "A", "", right, right)])
        #expect(displays.map(\.id.rawValue) == ["A", "display-2"])
        #expect(displays.map(\.frame) == [left, right])
    }

    @Test func displaysWithoutUUIDStaySeparate() {
        let displays = Display.identify([(1, nil, "", left, left), (2, nil, "", right, right)])
        #expect(displays.map(\.id.rawValue) == ["display-1", "display-2"])
    }

    @Test func realDisplaysHaveAUUIDAndCoverTheirScreen() {
        let displays = Display.connected()
        #expect(displays.count == NSScreen.screens.count)
        #expect(displays.allSatisfy { UUID(uuidString: $0.id.rawValue) != nil })
        #expect(displays.map(\.name) == NSScreen.screens.map(\.localizedName))
        #expect(displays.map(\.frame) == NSScreen.screens.map(\.frame))
        #expect(displays.map(\.usableFrame) == NSScreen.screens.map(\.visibleFrame))
        #expect(displays == Display.connected())
    }
}
