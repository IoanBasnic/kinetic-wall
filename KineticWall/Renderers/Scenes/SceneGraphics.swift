import CoreGraphics
import CoreVideo
import IOSurface
import Metal
import Synchronization

/// Everything a scene depends on. The layout must match `Moment` in `SceneShader`.
///
/// Nothing is remembered from one frame to the next. So a scene can be paused, continued anywhere, or drawn
/// as a single picture.
nonisolated struct SceneMoment: Equatable, Sendable {
    /// The size of the picture in pixels.
    var size: SIMD2<Float>
    /// Where the pointer is, in heights of the display from the top left.
    var pointer = SIMD2<Float>()
    /// In heights per second.
    var velocity = SIMD2<Float>()
    /// How much the scene notices the pointer, from 0 to 1.
    var presence: Float = 0
    /// In seconds.
    var time = Float(WallpaperScene.startTime)
}

/// Draws scenes with the graphics chip.
nonisolated final class SceneGraphics: Sendable {
    enum Problem: LocalizedError {
        case unavailable

        var errorDescription: String? { String(localized: "This Mac can’t draw animated scenes.") }
    }

    /// A scene whose shaders are compiled.
    struct Prepared: Sendable {
        fileprivate let layers: [(layer: SceneLayer, pipeline: any MTLRenderPipelineState)]
    }

    /// Ten bits for each color instead of eight, for smooth transitions between dark colors.
    static let pixelFormat = MTLPixelFormat.bgr10a2Unorm
    /// The colors of the shaders are meant for this color space.
    static let colorSpace = CGColorSpace(name: CGColorSpace.displayP3)

    /// Nil on a Mac without a usable graphics chip.
    static let shared = SceneGraphics()

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let compilations = Mutex<[WallpaperScene: Task<Prepared, any Error>]>([:])

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        (self.device, self.queue) = (device, queue)
    }

    /// Compiles the shaders of a scene, once for all displays.
    func prepare(_ scene: WallpaperScene) async throws -> Prepared {
        let compilation = compilations.withLock { compilations in
            let compilation = compilations[scene] ?? Task { [device] in try await Self.compile(scene, for: device) }
            compilations[scene] = compilation
            return compilation
        }
        return try await compilation.value
    }

    @concurrent
    private static func compile(_ scene: WallpaperScene, for device: any MTLDevice) async throws -> Prepared {
        let library = try await device.makeLibrary(source: scene.shader, options: nil)
        var layers: [(SceneLayer, any MTLRenderPipelineState)] = []
        for layer in scene.layers {
            let description = MTLRenderPipelineDescriptor()
            description.vertexFunction = library.makeFunction(name: layer.vertex)
            description.fragmentFunction = library.makeFunction(name: layer.fragment)
            guard let colors = description.colorAttachments[0] else { throw Problem.unavailable }
            colors.pixelFormat = pixelFormat
            // The shaders decide for each pixel how much of the picture below stays visible: all of it for
            // light, which only adds to it, and nothing for something solid.
            colors.isBlendingEnabled = true
            colors.sourceRGBBlendFactor = .one
            colors.destinationRGBBlendFactor = .oneMinusSourceAlpha
            colors.sourceAlphaBlendFactor = .one
            colors.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            layers.append((layer, try await device.makeRenderPipelineState(descriptor: description)))
        }
        return Prepared(layers: layers)
    }

    /// Draws one moment.
    ///
    /// - Parameter finish: Can add something to do after drawing, for example to show the result.
    func draw(
        _ scene: Prepared, at moment: SceneMoment, into picture: any MTLTexture, finish: (any MTLCommandBuffer) -> Void
    ) {
        let description = MTLRenderPassDescriptor()
        description.colorAttachments[0].texture = picture
        description.colorAttachments[0].loadAction = .clear
        description.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        description.colorAttachments[0].storeAction = .store
        guard let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: description) else { return }
        var moment = moment
        encoder.setVertexBytes(&moment, length: MemoryLayout<SceneMoment>.stride, index: 0)
        encoder.setFragmentBytes(&moment, length: MemoryLayout<SceneMoment>.stride, index: 0)
        for (layer, pipeline) in scene.layers {
            encoder.setRenderPipelineState(pipeline)
            let copies = layer.copies.map { max(1, Int(Float($0) * moment.size.x / moment.size.y)) } ?? 1
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: layer.corners, instanceCount: copies)
        }
        encoder.endEncoding()
        finish(commands)
        commands.commit()
    }

    /// Draws one moment into memory that a layer can show as it is. An ordinary picture would first be
    /// converted, which takes 60 ms on the main thread for a whole display.
    @concurrent
    func surface(of scene: WallpaperScene, at moment: SceneMoment) async throws -> IOSurface {
        let prepared = try await prepare(scene)
        let width = Int(moment.size.x), height = Int(moment.size.y)
        let description = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false
        )
        description.usage = .renderTarget
        guard let surface = IOSurface(properties: [
            .width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_ARGB2101010LEPacked,
        ]), let texture = device.makeTexture(descriptor: description, iosurface: surface, plane: 0) else {
            throw Problem.unavailable
        }
        if let colors = Self.colorSpace?.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, colors) }
        await withCheckedContinuation { finished in
            draw(prepared, at: moment, into: texture) { $0.addCompletedHandler { _ in finished.resume() } }
        }
        return surface
    }

    /// Draws one moment as an ordinary picture, for example to store it.
    @concurrent
    func picture(of scene: WallpaperScene, at moment: SceneMoment) async throws -> CGImage {
        let surface = try await surface(of: scene, at: moment)
        let width = surface.width, height = surface.height, rowBytes = surface.bytesPerRow
        surface.lock(options: .readOnly, seed: nil)
        let bytes = Data(bytes: surface.baseAddress, count: rowBytes * height)
        surface.unlock(options: .readOnly, seed: nil)
        guard let space = Self.colorSpace else { throw Problem.unavailable }
        let layout = CGImagePixelFormatInfo.RGB101010.rawValue | CGImageByteOrderInfo.order32Little.rawValue
            | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let provider = CGDataProvider(data: bytes as CFData), let picture = CGImage(
            width: width, height: height, bitsPerComponent: 10, bitsPerPixel: 32, bytesPerRow: rowBytes, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: layout), provider: provider, decode: nil, shouldInterpolate: true,
            intent: .defaultIntent
        ) else { throw Problem.unavailable }
        return picture
    }
}
