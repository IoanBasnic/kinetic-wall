import CoreGraphics
import Testing
@testable import KineticWall

struct DominantColorTests {
    /// A picture of horizontal stripes: each color with the share of the height that it fills.
    private func picture(_ stripes: [(color: (Double, Double, Double), share: Double)]) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        var y = 0.0
        for (color, share) in stripes {
            context.setFillColor(try #require(CGColor(colorSpace: space, components: [color.0, color.1, color.2, 1])))
            context.fill(CGRect(x: 0, y: y, width: 320, height: share * 200))
            y += share * 200
        }
        return try #require(context.makeImage())
    }

    @Test(arguments: [
        ((0.90, 0.10, 0.10), ColorFamily.red), ((0.95, 0.55, 0.10), .orange), ((0.95, 0.90, 0.20), .yellow),
        ((0.20, 0.60, 0.25), .green), ((0.10, 0.60, 0.60), .teal), ((0.10, 0.30, 0.80), .blue),
        ((0.45, 0.20, 0.75), .purple), ((0.95, 0.40, 0.70), .pink), ((1.00, 0.75, 0.80), .pink),
        ((0.40, 0.25, 0.10), .brown), ((0.03, 0.03, 0.05), .black), ((0.50, 0.50, 0.52), .gray), ((0.97, 0.97, 0.97), .white),
        // The deep blue of a night sky and the dark green of a forest are still colors.
        ((0.05, 0.10, 0.25), .blue), ((0.05, 0.20, 0.08), .green),
    ] as [((Double, Double, Double), ColorFamily)])
    func namesColorsLikePeopleDo(color: (Double, Double, Double), family: ColorFamily) throws {
        #expect(ColorFamily(red: color.0, green: color.1, blue: color.2) == family)
        let found = DominantColor(of: try picture([(color, 1)]))
        #expect(found.family == family)
        #expect(abs(found.red - color.0) < 0.02 && abs(found.green - color.1) < 0.02 && abs(found.blue - color.2) < 0.02)
    }

    @Test func aColorWinsOverMoreBlack() throws {
        let night = try picture([((0.02, 0.02, 0.02), 0.8), ((0.1, 0.3, 0.8), 0.2)])
        #expect(DominantColor(of: night).family == .blue)
    }

    @Test func aSmallSpotOfColorDoesNotWin() throws {
        let fog = try picture([((0.6, 0.6, 0.6), 0.95), ((0.9, 0.1, 0.1), 0.05)])
        #expect(DominantColor(of: fog).family == .gray)
    }

    @Test func theLargestOfSeveralColorsWins() throws {
        let beach = try picture([((0.2, 0.5, 0.9), 0.5), ((0.95, 0.85, 0.3), 0.3), ((0.2, 0.6, 0.2), 0.2)])
        #expect(DominantColor(of: beach).family == .blue)
    }
}
