import SwiftUI
import Testing
@testable import KineticWall

/// Eight tiles in three columns: two full rows and one with two.
struct GridStepTests {
    @Test(arguments: [
        (GridStep.left, 0, 0), (.left, 3, 2), (.right, 2, 3), (.right, 7, 7),
        (.up, 1, 1), (.up, 7, 4), (.down, 0, 3), (.down, 4, 7),
        // Below the third column, the last row is too short.
        (.down, 5, 7), (.down, 6, 6), (.down, 7, 7),
        (.first, 5, 0), (.last, 2, 7),
    ])
    func leadsToTheNeighbor(step: GridStep, from: Int, to: Int) {
        #expect(step.next(from: from, count: 8, columns: 3) == to)
    }

    @Test func beginsWhereTheUserIsLooking() {
        for step in [GridStep.left, .right, .up, .down] {
            #expect(step.next(from: nil, count: 100, columns: 4, firstVisible: 40) == 40)
            #expect(step.next(from: nil, count: 10, columns: 4, firstVisible: 40) == 9, "Fewer after a search")
        }
    }

    @Test func anEmptyGridHasNothingToSelect() {
        #expect(GridStep.allCases.allSatisfy { $0.next(from: nil, count: 0, columns: 3) == nil && $0.next(from: 5, count: 0, columns: 3) == nil })
    }

    /// Whatever the grid looks like, a key never leaves it.
    @Test func staysInside() {
        for count in 1...12 {
            for columns in 1...5 {
                for step in GridStep.allCases {
                    for current in 0..<count {
                        let next = step.next(from: current, count: count, columns: columns)
                        #expect(next.map { (0..<count).contains($0) } == true)
                    }
                }
            }
        }
    }

    /// Up and down would lead to the wrong tile otherwise.
    @MainActor
    @Test(arguments: [270.0, 539, 540, 799, 800, 910, 1059, 1060, 1320])
    func countsColumnsLikeSwiftUI(width: Double) async throws {
        final class Positions { var found: Set<Double> = [] }
        let layout = GridLayout(minimum: 240, maximum: 340, spacing: 20, lineSpacing: 22), positions = Positions()
        let grid = LazyVGrid(columns: layout.items, spacing: layout.lineSpacing) {
            ForEach(0..<12, id: \.self) { _ in
                Color.clear.frame(height: 10)
                    .onGeometryChange(for: Double.self) { $0.frame(in: .global).minX.rounded() } action: { positions.found.insert($0) }
            }
        }
        let view = NSHostingView(rootView: grid.padding(GridLayout.margin).frame(width: width))
        view.frame = CGRect(x: 0, y: 0, width: width, height: 400)
        view.layoutSubtreeIfNeeded()
        try await eventually("The grid is laid out") { !positions.found.isEmpty }
        #expect(positions.found.count == layout.columns(in: width))
    }
}
