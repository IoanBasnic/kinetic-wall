import CoreGraphics
import Testing
@testable import KineticWall

struct DisplayChangesTests {
    private let a = Display.pretend("A", slot: 0)
    private let b = Display.pretend("B", slot: 1)
    private let c = Display.pretend("C", slot: 2)

    private func changes(from windows: [Display], to connected: [Display]) -> DisplayChanges {
        DisplayChanges(
            windows: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.frame) }), connected: connected
        )
    }

    @Test func nothingChanged() {
        #expect(changes(from: [a, b], to: [a, b]).isEmpty)
        #expect(changes(from: [a, b], to: [b, a]).isEmpty, "The order doesn't matter")
        #expect(changes(from: [], to: []).isEmpty)
    }

    @Test func connecting() {
        let changes = changes(from: [a], to: [a, b, c])
        #expect(changes.added == [b, c])
        #expect(changes.reframed.isEmpty)
        #expect(changes.removed.isEmpty)
    }

    @Test func removing() {
        let changes = changes(from: [a, b], to: [a])
        #expect(changes.added.isEmpty)
        #expect(changes.reframed.isEmpty)
        #expect(changes.removed == [b.id])
    }

    @Test func removingAll() {
        #expect(changes(from: [a, b], to: []).removed == [a.id, b.id])
    }

    @Test func rearranging() {
        let moved = Display.pretend("B", slot: -1)
        let changes = changes(from: [a, b], to: [a, moved])
        #expect(changes.added.isEmpty)
        #expect(changes.reframed == [moved])
        #expect(changes.removed.isEmpty)
    }

    @Test func resizing() {
        let resized = Display.pretend("A", slot: 0, size: CGSize(width: 64, height: 40))
        #expect(changes(from: [a, b], to: [resized, b]).reframed == [resized])
    }

    @Test func everythingAtOnce() {
        let moved = Display.pretend("B", slot: 5)
        let changes = changes(from: [a, b], to: [moved, c])
        #expect(changes.added == [c])
        #expect(changes.reframed == [moved])
        #expect(changes.removed == [a.id])
    }
}
