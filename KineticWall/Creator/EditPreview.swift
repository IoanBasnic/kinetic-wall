import AppKit
import AVFoundation
import Observation

/// Plays an edit in a loop while the user works on it. Always shows the whole picture: which part of it is
/// used can then change at once, without preparing the video again.
@Observable
final class EditPreview {
    /// Where the wallpaper is, in seconds from its beginning.
    private(set) var time = 0.0
    private(set) var isPlaying: Bool
    /// Small pictures of the original, evenly spread over its length.
    private(set) var filmstrip: [CGImage] = []

    @ObservationIgnored let view = EditPreviewView()
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let details: VideoFile.Details

    /// The page that has appeared last. Only this one can stop the preview.
    @ObservationIgnored private var page: UUID?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NotificationObserver?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    /// What the user wants to see.
    @ObservationIgnored private var wanted: VideoEdit?
    /// What is playing or being prepared.
    @ObservationIgnored private var shown: VideoEdit?
    /// The length of the wallpaper that is playing.
    @ObservationIgnored private var length = 0.0

    /// The moment of the original that is shown instead of the wallpaper.
    @ObservationIgnored private var stillTime: Double?
    @ObservationIgnored private var stills: Task<Void, Never>?
    @ObservationIgnored private var stillGenerator: AVAssetImageGenerator?
    @ObservationIgnored private var glance: Task<Void, Never>?

    /// Enough for the preview, and much easier to draw than 4K.
    private static let longestSide = 1600.0

    /// - Parameter startsPlaying: With “Reduce motion”, nothing should move before the user wants it to.
    init(
        file: URL, details: VideoFile.Details,
        startsPlaying: Bool = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) {
        self.file = file
        self.details = details
        isPlaying = startsPlaying
        view.visibilityDidChange = { [weak self] in self?.updatePlayback() }
    }

    isolated deinit { stop() }

    // MARK: - Pages

    /// Plays an edit on a page that has just appeared.
    ///
    /// - Parameter page: Tells the page apart from others that show the same preview.
    func appear(on page: UUID, with edit: VideoEdit) {
        self.page = page
        show(edit)
    }

    /// Stops when a page is gone, unless another one has taken its place.
    ///
    /// When the main window gets its content, SwiftUI makes the page twice. The first one disappears only after the
    /// second one has appeared.
    func disappear(from page: UUID) {
        if page == self.page { stop() }
    }

    // MARK: - Playing

    /// Plays an edit. Does nothing if only the part of the picture has changed.
    func show(_ edit: VideoEdit) {
        wanted = edit
        // While the user drags a handle, a still picture is visible. The wallpaper has to wait.
        guard stillTime == nil, !edit.playsLike(shown) else { return }
        // After a change of the loop point, that is what the user wants to see.
        let isNewLoop = shown.map { $0.end != edit.end || $0.crossfade != edit.crossfade } ?? false
        shown = edit
        preparation?.cancel()
        preparation = Task {
            // While a slider moves, only its last position matters.
            guard (try? await Task.sleep(for: .milliseconds(120))) != nil else { return }
            let video = try? await EditedVideo.small(
                edit, of: file, details: details, isCropped: false, longestSide: Self.longestSide, lasting: 120
            )
            guard !Task.isCancelled else { return }
            if let video { await play(video, from: isNewLoop ? max(0, video.timing.duration.seconds - 1.5) : 0) }
            // Until now, a still picture may have covered the change.
            if stillTime == nil, !Task.isCancelled { view.show(nil) }
        }
    }

    func togglePlayback() {
        isPlaying.toggle()
        updatePlayback()
    }

    /// - Parameter time: In seconds of the wallpaper.
    func jump(to time: Double) {
        self.time = min(max(time, 0), length)
        player?.seek(to: Self.moment(self.time), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Jumps to shortly before the wallpaper starts over.
    func showLoop() {
        jump(to: length - 1.5)
        if !isPlaying { togglePlayback() }
    }

    /// Frees the video and all pictures. `show` and `loadFilmstrip` start again.
    ///
    /// SwiftUI can hold on to a page that is gone, and with it to this object. So everything large has to go now.
    func stop() {
        for task in [preparation, stills, glance] { task?.cancel() }
        removePlayer()
        (shown, stillTime, stills, stillGenerator) = (nil, nil, nil, nil)
        (time, filmstrip) = (0, [])
        view.removeAll()
    }

    private func play(_ video: EditedVideo, from start: Double) async {
        let item = AVPlayerItem(asset: video.timeline)
        item.videoComposition = video.drawing
        let next = AVPlayer(playerItem: item)
        next.isMuted = true
        next.preventsDisplaySleepDuringVideoPlayback = false
        next.actionAtItemEnd = .none
        await next.seek(to: Self.moment(start), toleranceBefore: .zero, toleranceAfter: .zero)
        // The one before stays visible until the new one has a picture.
        guard await view.show(next) else { return next.replaceCurrentItem(with: nil) }

        removePlayer()
        player = next
        (time, length) = (start, video.timing.duration.seconds)
        // Here, after two minutes, a tiny pause is not worth more effort.
        endObserver = NotificationObserver(AVPlayerItem.didPlayToEndTimeNotification, in: .default) { [weak next] in
            if let next, let item = next.currentItem, item.currentTime() >= item.duration { next.seek(to: .zero) }
        }
        timeObserver = next.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 15), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.length > 0 else { return }
                self.time = time.seconds.truncatingRemainder(dividingBy: self.length)
            }
        }
        updatePlayback()
    }

    private func removePlayer() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        player?.replaceCurrentItem(with: nil)
        (player, timeObserver, endObserver) = (nil, nil, nil)
    }

    private func updatePlayback() {
        if isPlaying, view.isOnScreen, stillTime == nil { player?.play() } else { player?.pause() }
    }

    nonisolated private static func moment(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 90_000)
    }

    // MARK: - Pictures of the original

    /// Shows a frame of the original instead, while the user looks for the right one.
    ///
    /// - Parameter time: In seconds of the original. Nil goes back to the wallpaper.
    func showOriginal(at time: Double?) {
        glance?.cancel()
        stillTime = time
        updatePlayback()
        if time != nil {
            loadStills()
        } else if let wanted, !wanted.playsLike(shown) {
            show(wanted)
        } else {
            view.show(nil)
        }
    }

    /// Shows a frame of the original for a moment.
    func glance(at time: Double) {
        showOriginal(at: time)
        glance = Task {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            showOriginal(at: nil)
        }
    }

    /// Loads one after the other. By the time one is ready, the user may be somewhere else already.
    private func loadStills() {
        guard stills == nil else { return }
        stills = Task {
            var last: Double?
            while let time = stillTime, time != last, !Task.isCancelled {
                last = time
                if let image = try? await still(at: time), stillTime != nil { view.show(image) }
            }
            // After `stop`, another one may be running.
            if !Task.isCancelled { stills = nil }
        }
    }

    private func still(at time: Double) async throws -> CGImage {
        if stillGenerator == nil {
            // Drawn like the preview, so that nothing changes but the moment.
            let whole = VideoEdit(start: 0, end: details.duration)
            stillGenerator = Self.generator(for: try await .small(
                whole, of: file, details: details, isCropped: false, longestSide: Self.longestSide
            ))
        }
        guard let stillGenerator else { throw CancellationError() }
        // `image(at:)` would need a generator that nothing else has access to.
        return try await withCheckedThrowingContinuation { continuation in
            stillGenerator.generateCGImageAsynchronously(for: Self.moment(time)) { image, _, error in
                if let image { continuation.resume(returning: image) } else { continuation.resume(throwing: error ?? CancellationError()) }
            }
        }
    }

    /// A small picture of the finished wallpaper.
    ///
    /// - Parameter time: In seconds of the wallpaper.
    func picture(of edit: VideoEdit, at time: Double) async -> CGImage? {
        try? await Self.picture(of: edit, at: time, from: file, details: details)
    }

    @concurrent
    nonisolated private static func picture(
        of edit: VideoEdit, at time: Double, from file: URL, details: VideoFile.Details
    ) async throws -> CGImage {
        let video = try await EditedVideo.small(edit, of: file, details: details, isCropped: true, longestSide: 360)
        return try await generator(for: video).image(at: moment(time)).image
    }

    nonisolated private static func generator(for video: EditedVideo) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: video.timeline)
        generator.videoComposition = video.drawing
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return generator
    }

    func loadFilmstrip(count: Int = 16) async {
        guard filmstrip.isEmpty else { return }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file)), step = details.duration / Double(count)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        // Any frame nearby is good enough, and some are quicker to get.
        generator.requestedTimeToleranceBefore = Self.moment(step / 2)
        generator.requestedTimeToleranceAfter = Self.moment(step / 2)
        var images: [CGImage] = []
        for await result in generator.images(for: (0..<count).map { Self.moment((Double($0) + 0.5) * step) }) {
            if let image = try? result.image { images.append(image) }
        }
        if !Task.isCancelled { filmstrip = images }
    }
}

extension VideoEdit {
    /// Whether another edit has the same frames, wherever the picture is cropped.
    fileprivate func playsLike(_ other: VideoEdit?) -> Bool {
        guard let other else { return false }
        return (start, end, speed, usableCrossfade) == (other.start, other.end, other.speed, other.usableCrossfade)
    }
}

/// Shows the player of a preview, or a still picture on top of it. Its size must have the shape of the video.
final class EditPreviewView: NSView {
    var visibilityDidChange: () -> Void = {}
    private var current: PlayerView?
    private let still = CALayer()
    private var visibility: NotificationObserver?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        still.contentsGravity = .resize
        still.zPosition = 1
        still.isHidden = true
        layer?.addSublayer(still)
        visibility = NotificationObserver(NSWindow.didChangeOcclusionStateNotification, in: .default) { [weak self] in
            self?.visibilityDidChange()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("EditPreviewView is only created in code") }

    var isOnScreen: Bool { window?.occlusionState.contains(.visible) == true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibilityDidChange()
    }

    override func layout() {
        super.layout()
        // Without this the still picture would glide into place.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        still.frame = bounds
        CATransaction.commit()
    }

    /// Replaces the player as soon as the new one has a picture.
    ///
    /// - Returns: False if that didn't happen in time, or if the task was cancelled.
    func show(_ player: AVPlayer) async -> Bool {
        let next = PlayerView()
        next.frame = bounds
        next.autoresizingMask = [.width, .height]
        next.playerLayer.videoGravity = .resize
        next.playerLayer.player = player
        addSubview(next, positioned: .below, relativeTo: current)
        for _ in 0..<300 where !next.playerLayer.isReadyForDisplay {
            guard (try? await Task.sleep(for: .milliseconds(10))) != nil else { break }
        }
        guard next.playerLayer.isReadyForDisplay, !Task.isCancelled else {
            next.playerLayer.player = nil
            next.removeFromSuperview()
            return false
        }
        current?.playerLayer.player = nil
        current?.removeFromSuperview()
        current = next
        return true
    }

    /// Shows a still picture on top, or nothing.
    func show(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        still.contents = image
        still.isHidden = image == nil
        CATransaction.commit()
    }

    func removeAll() {
        show(nil)
        current?.playerLayer.player = nil
        current?.removeFromSuperview()
        current = nil
    }
}
