import AppKit
import Testing
@testable import KineticWall

struct CoverageTests {
    private let area = CGRect(x: 100, y: 50, width: 200, height: 100)

    private func share(_ rectangles: CGRect...) -> Double { Coverage.share(of: area, coveredBy: rectangles) }

    @Test func nothingCoversAnEmptyDesktop() {
        #expect(share() == 0)
        #expect(share(CGRect(x: 0, y: 0, width: 100, height: 500)) == 0, "Next to the area, not over it")
    }

    @Test func oneWindowCoversEverything() {
        #expect(share(area) == 1)
        #expect(share(area.insetBy(dx: -500, dy: -500)) == 1)
    }

    @Test func onlyThePartInsideTheAreaCounts() {
        #expect(share(CGRect(x: 0, y: 0, width: 200, height: 500)) == 0.5)
        #expect(share(CGRect(x: 100, y: 50, width: 50, height: 50)) == 0.125)
    }

    @Test func overlappingWindowsCountOnce() {
        let left = CGRect(x: 100, y: 50, width: 150, height: 100), right = CGRect(x: 150, y: 50, width: 150, height: 100)
        #expect(share(left, left, left) == 0.75)
        #expect(share(left, right) == 1)
        #expect(share(CGRect(x: 100, y: 50, width: 100, height: 100), CGRect(x: 150, y: 100, width: 100, height: 50)) == 0.625)
    }

    @Test func aGapInTheMiddleIsNoticed() {
        let frame = [
            CGRect(x: 100, y: 50, width: 200, height: 25), CGRect(x: 100, y: 125, width: 200, height: 25),
            CGRect(x: 100, y: 50, width: 50, height: 100), CGRect(x: 250, y: 50, width: 50, height: 100),
        ]
        #expect(Coverage.share(of: area, coveredBy: frame) == 0.75)
    }

    /// macOS leaves 8 points between tiled windows and around them.
    @Test(arguments: [CGSize(width: 1710, height: 1022), CGSize(width: 1440, height: 815)])
    func tiledWindowsCountAsCovering(desktop: CGSize) {
        let area = CGRect(origin: .zero, size: desktop)
        let width = (desktop.width - 24) / 2, height = (desktop.height - 24) / 2
        let tiles = [
            CGRect(x: 8, y: 8, width: width, height: height),
            CGRect(x: 16 + width, y: 8, width: width, height: height),
            CGRect(x: 8, y: 16 + height, width: width, height: height),
            CGRect(x: 16 + width, y: 16 + height, width: width, height: height),
        ]
        #expect(Coverage.share(of: area, coveredBy: tiles) >= Coverage.threshold)
        #expect(Coverage.share(of: area, coveredBy: Array(tiles.dropLast())) < Coverage.threshold)
    }

    @Test func manyWindowsAreCheckedQuickly() {
        let windows = (0..<60).map { (n: Int) in CGRect(x: 100 + n, y: 50 + n, width: 40 + n, height: 30 + n) }
        let duration = ContinuousClock().measure { _ = Coverage.share(of: area, coveredBy: windows) }
        #expect(duration < .milliseconds(50))
    }
}
