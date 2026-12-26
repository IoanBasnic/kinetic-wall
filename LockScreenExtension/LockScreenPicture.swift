import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import VideoToolbox

/// A still picture in memory that the graphics chip and macOS can read without making a copy.
nonisolated struct LockScreenPicture: @unchecked Sendable {
    enum Problem: Error { case unreadable }

    /// Two pictures with the same name are the same.
    let name: String
    /// Never changed after it was drawn. That makes it safe to use from everywhere.
    private let pixels: CVPixelBuffer

    @concurrent
    static func load(_ file: URL) async throws -> LockScreenPicture {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let picture = LockScreenPicture(
                  name: file.lastPathComponent, width: image.width, height: image.height, space: image.colorSpace,
                  draw: { $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) }
              ) else { throw Problem.unreadable }
        return picture
    }

    /// Shown while the app has prepared nothing: a calm transition between two blues.
    static func placeholder() -> LockScreenPicture? {
        LockScreenPicture(name: "placeholder", width: 960, height: 600, space: nil) { context in
            let colors = [CGColor(srgbRed: 0.05, green: 0.09, blue: 0.2, alpha: 1), CGColor(srgbRed: 0.1, green: 0.38, blue: 0.5, alpha: 1)]
            guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return }
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 960, y: 600), options: [])
        }
    }

    private init?(name: String, width: Int, height: Int, space: CGColorSpace?, draw: (CGContext) -> Void) {
        // Only spaces with red, green and blue fit into this kind of memory.
        let space = space.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary, &pixels)
        guard let pixels, let space else { return nil }
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        draw(context)
        CVBufferSetAttachment(pixels, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate)
        if let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue(), let colors = space.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, colors)
        }
        self.name = name
        self.pixels = pixels
    }

    var size: CGSize { CGSize(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels)) }

    /// For a plain layer.
    var surface: IOSurface? { CVPixelBufferGetIOSurface(pixels).map { unsafeBitCast($0.takeUnretainedValue(), to: IOSurface.self) } }

    /// For storing it.
    var image: CGImage? {
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image)
        return image
    }

    /// For a video layer, which shows it at once, whatever its clock says.
    func sample() -> CMSampleBuffer? {
        guard let format = try? CMFormatDescription(imageBuffer: pixels),
              let sample = try? CMSampleBuffer(
                  imageBuffer: pixels, formatDescription: format,
                  sampleTiming: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
              ) else { return nil }
        sample.sampleAttachments[0][.displayImmediately] = true
        return sample
    }

    // MARK: - For macOS

    private static var snapshotField: (type: NSObject.Type, offset: Int)? {
        guard let type = NSClassFromString("WallpaperSnapshotXPC") as? NSObject.Type,
              let field = class_getInstanceVariable(type, "rawValue"),
              ivar_getOffset(field) + MemoryLayout<UnsafeRawPointer>.size == class_getInstanceSize(type) else { return nil }
        return (type, ivar_getOffset(field))
    }

    /// Whether this macOS takes still pictures in the way that `snapshot()` hands them over.
    static var fitsSnapshots: Bool { snapshotField != nil }

    /// The picture in the form in which macOS asks for it.
    ///
    /// Apple's class can't be described like the others, because it holds shared memory. So the picture is
    /// written into its only field, after checking that it fits.
    func snapshot() -> NSObject? {
        guard let surface, let (type, offset) = Self.snapshotField,
              let object = class_createInstance(type, 0) as? NSObject else { return nil }
        // The object releases the picture when it goes away, so it needs a reference of its own.
        let reference = Unmanaged.passRetained(surface).toOpaque()
        Unmanaged.passUnretained(object).toOpaque().storeBytes(of: reference, toByteOffset: offset, as: UnsafeRawPointer.self)
        return object
    }
}

nonisolated extension LockScreenPicture: Equatable {
    static func == (a: LockScreenPicture, b: LockScreenPicture) -> Bool { a.name == b.name }
}
