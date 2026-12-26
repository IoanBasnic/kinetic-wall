import AppKit
import CoreMedia
import ScreenCaptureKit
import Synchronization

/// Records which frames of a test clip a window shows, and when each one appeared on screen.
///
/// An app can record its own windows without the screen recording permission.
final class WindowRecorder: NSObject, SCStreamOutput {
    struct Frame {
        /// In seconds, from the system's clock.
        let shownAt: Double
        /// Nil if the picture was blank or didn't show a readable frame number.
        let number: Int?
        /// The red, green and blue of the background, from 0 to 1.
        let background: SIMD3<Double>
    }

    enum RecordingError: Error, CustomStringConvertible {
        case windowNotFound
        case nothingRecorded

        var description: String {
            switch self {
            case .windowNotFound: "macOS doesn't list the window to record"
            case .nothingRecorded: "No picture arrived. Is the display awake and showing the desktop?"
            }
        }
    }

    private let clip: TestVideo
    private let frames = Mutex<[Frame]>([])

    private init(clip: TestVideo) { self.clip = clip }

    /// Everything the window showed for `duration`: the picture at the start, then one entry per change.
    @MainActor
    static func record(_ window: NSWindow, showing clip: TestVideo, for duration: Duration) async throws -> [Frame] {
        let number = CGWindowID(window.windowNumber)
        guard let target = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == number })
        else { throw RecordingError.windowNotFound }

        let configuration = SCStreamConfiguration()
        configuration.width = 640
        configuration.height = Int(640 * window.frame.height / window.frame.width)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 240)
        configuration.queueDepth = 8
        configuration.showsCursor = false

        let recorder = WindowRecorder(clip: clip)
        let stream = SCStream(
            filter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration, delegate: nil
        )
        try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: DispatchQueue(label: "WindowRecorder"))
        try await stream.startCapture()
        // On a busy Mac the first picture can take a while.
        let deadline = ContinuousClock.now + .seconds(5)
        while recorder.frames.withLock(\.isEmpty), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: duration)
        try await stream.stopCapture()

        let frames = recorder.frames.withLock { $0 }
        guard !frames.isEmpty else { throw RecordingError.nothingRecorded }
        return frames
    }

    /// What a window shows right now, small and as brightness from 0 to 1 for each pixel.
    @MainActor
    static func brightness(of window: NSWindow) async throws -> [Double] {
        let number = CGWindowID(window.windowNumber)
        guard let target = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == number })
        else { throw RecordingError.windowNotFound }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(window.frame.width)
        configuration.height = Int(window.frame.height)
        configuration.showsCursor = false
        // Right after other recordings, macOS sometimes refuses the first attempts. On a busy Mac that can last.
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if let image = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration
            ) { return brightness(of: image) }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw RecordingError.nothingRecorded
    }

    static func brightness(of image: CGImage) -> [Double] {
        let width = 80, height = 50
        var bytes = [UInt8](repeating: 0, count: width * height)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            )?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return bytes.map { Double($0) / 255 }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue,
              let displayTime = info[.displayTime] as? UInt64,
              let picture = sample.imageBuffer else { return }
        let shownAt = CMClockMakeHostTimeFromSystemUnits(displayTime).seconds
        let frame = Frame(shownAt: shownAt, number: clip.frameNumber(in: picture), background: Self.background(of: picture))
        frames.withLock { $0.append(frame) }
    }

    /// Reads a pixel near the top left corner, where test clips show nothing but their background.
    private static func background(of picture: CVPixelBuffer) -> SIMD3<Double> {
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(picture) else { return .zero }
        let pixel = base + CVPixelBufferGetHeight(picture) / 20 * CVPixelBufferGetBytesPerRow(picture) + CVPixelBufferGetWidth(picture) / 20 * 4
        let bytes = (0..<3).map { Double(pixel.load(fromByteOffset: $0, as: UInt8.self)) / 255 }
        return SIMD3(bytes[2], bytes[1], bytes[0])
    }
}
