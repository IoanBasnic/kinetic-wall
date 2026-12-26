import CoreGraphics
import Foundation
import Testing
@testable import KineticWall

struct WallpaperSceneTests {
    // MARK: Pictures

    /// A drawn moment, as brightness from 0 to 1 for each pixel.
    private struct Picture {
        let width: Int
        let height: Int
        let pixels: [Double]

        var average: Double { pixels.reduce(0, +) / Double(pixels.count) }
        var range: Double { (pixels.max() ?? 0) - (pixels.min() ?? 0) }

        /// The average difference to another picture, in a rectangle measured in heights.
        func difference(to other: Picture, in area: CGRect? = nil) -> Double {
            let area = area ?? CGRect(x: 0, y: 0, width: Double(width) / Double(height), height: 1)
            var sum = 0.0, count = 0.0
            for y in Int(area.minY * Double(height))..<min(Int(area.maxY * Double(height)), height) {
                for x in max(Int(area.minX * Double(height)), 0)..<min(Int(area.maxX * Double(height)), width) {
                    sum += abs(pixels[y * width + x] - other.pixels[y * width + x])
                    count += 1
                }
            }
            return sum / max(count, 1)
        }
    }

    private func picture(
        of scene: WallpaperScene, at time: Double = WallpaperScene.startTime, pointer: SIMD2<Float>? = nil,
        width: Int = 480, height: Int = 300
    ) async throws -> Picture {
        var moment = SceneMoment(size: SIMD2(Float(width), Float(height)))
        moment.time = Float(time)
        if let pointer { (moment.pointer, moment.presence) = (pointer, 1) }
        let image = try await #require(SceneGraphics.shared).picture(of: scene, at: moment)
        #expect(image.width == width && image.height == height)
        var bytes = [UInt8](repeating: 0, count: width * height)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            )?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return Picture(width: width, height: height, pixels: bytes.map { Double($0) / 255 })
    }

    @Test(arguments: WallpaperScene.allCases)
    func thereIsSomethingToSee(scene: WallpaperScene) async throws {
        for time in [0, 12, 333, 899] {
            let picture = try await picture(of: scene, at: Double(time))
            #expect(picture.range > 0.3, "Second \(time)")
            #expect(picture.average > 0.02 && picture.average < 0.7, "Second \(time): \(picture.average)")
        }
    }

    @Test(arguments: WallpaperScene.allCases)
    func theSameMomentAlwaysLooksTheSame(scene: WallpaperScene) async throws {
        let first = try await picture(of: scene, at: 100), second = try await picture(of: scene, at: 100)
        #expect(first.pixels == second.pixels)
        #expect(try await picture(of: scene, at: 103).difference(to: first) > 0.001, "But it moves")
    }

    /// After a quarter of an hour the time starts over. Nobody should notice.
    @Test(arguments: WallpaperScene.allCases)
    func startingOverIsNotVisible(scene: WallpaperScene) async throws {
        let frame = 1.0 / 60, last = try await picture(of: scene, at: WallpaperScene.loop - frame)
        let first = try await picture(of: scene, at: 0), second = try await picture(of: scene, at: frame)
        let usual = second.difference(to: first), atTheSeam = first.difference(to: last)
        #expect(atTheSeam < usual * 2 + 0.0005, "\(atTheSeam) instead of about \(usual)")
    }

    /// Nothing may appear or vanish all of a sudden. The rain is left out, because its drops are fast.
    @Test(arguments: [WallpaperScene.drift, .fireflies])
    func movementsAreSmooth(scene: WallpaperScene) async throws {
        for step in 1...40 {
            let time = 40 + Double(step) * 0.7
            let before = try await picture(of: scene, at: time - 1.0 / 30), after = try await picture(of: scene, at: time)
            #expect(after.difference(to: before) < 0.006, "Second \(time)")
        }
    }

    // MARK: Pointer

    @Test(arguments: WallpaperScene.allCases)
    func theSceneReactsWhereThePointerIs(scene: WallpaperScene) async throws {
        let place = SIMD2<Float>(0.45, 0.6), alone = try await picture(of: scene), noticed = try await picture(of: scene, pointer: place)
        let near = noticed.difference(to: alone, in: CGRect(x: 0.25, y: 0.4, width: 0.4, height: 0.4))
        let far = noticed.difference(to: alone, in: CGRect(x: 1.2, y: 0, width: 0.4, height: 0.25))
        #expect(near > 0.004, "\(near)")
        #expect(far < near / 8, "\(far) far away, \(near) nearby")
    }

    /// The pointer is an umbrella: fewer drops and rings below it.
    @Test func underTheUmbrellaItStaysDry() async throws {
        /// How much changes from one frame to the next, which only drops do that quickly.
        func rain(at pointer: SIMD2<Float>?) async throws -> Double {
            var sum = 0.0
            for second in 20..<30 {
                let a = try await picture(of: .rain, at: Double(second), pointer: pointer), b = try await picture(of: .rain, at: Double(second) + 1.0 / 60, pointer: pointer)
                sum += b.difference(to: a, in: CGRect(x: 0.72, y: 0.42, width: 0.16, height: 0.16))
            }
            return sum
        }
        #expect(try await rain(at: SIMD2(0.8, 0.40)) < rain(at: nil) * 0.35)
    }

    // MARK: Shapes and rates

    @Test(arguments: WallpaperScene.allCases)
    func everyShapeOfDisplayIsFilled(scene: WallpaperScene) async throws {
        for (width, height) in [(240, 426), (640, 270), (300, 300)] {
            let picture = try await picture(of: scene, width: width, height: height)
            #expect(picture.range > 0.25, "\(width) × \(height)")
        }
    }

    @Test func smallPreviewsAreDrawnFinerThanDisplays() {
        #expect(WallpaperScene.drift.pixelsPerPoint(height: 1107) == 0.5 && WallpaperScene.rain.pixelsPerPoint(height: 1107) == 1)
        #expect(WallpaperScene.drift.pixelsPerPoint(height: 1692) == 0.5 && WallpaperScene.rain.pixelsPerPoint(height: 1692) == 1)
        for scene in WallpaperScene.allCases { #expect(scene.pixelsPerPoint(height: 200) == 2) }
    }

    @Test(arguments: WallpaperScene.allCases)
    func fewerFramesOnBattery(scene: WallpaperScene) {
        #expect(scene.framesPerSecond(.paused) == 0)
        #expect(scene.framesPerSecond(.reduced) < scene.framesPerSecond(.full))
        #expect(scene.framesPerSecond(.full) <= 60)
        // Otherwise some frames would stay longer than others on a display with 60 Hz.
        #expect(60 % scene.framesPerSecond(.full) == 0 && 60 % scene.framesPerSecond(.reduced) == 0)
    }

    // MARK: Files

    /// These names are stored in libraries.
    @Test func theNamesNeverChange() throws {
        #expect(WallpaperScene.allCases.map(\.fileName) == ["drift.scene", "fireflies.scene", "rain.scene"])
        for scene in WallpaperScene.allCases { #expect(try WallpaperScene(fileName: scene.fileName) == scene) }
        #expect(!WallpaperScene.isScene(fileName: "rain.mov"))
    }

    @Test func aSceneFromALaterVersionIsExplained() {
        let problem = #expect(throws: WallpaperScene.Problem.self) { try WallpaperScene(fileName: "snow.scene") }
        #expect(problem?.localizedDescription == "The scene “snow” needs a newer version of KineticWall.")
    }
}
