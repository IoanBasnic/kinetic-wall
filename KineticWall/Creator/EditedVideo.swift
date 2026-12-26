import AVFoundation

/// What an edit looks like, ready to be played or exported. Both use the same frames.
nonisolated struct EditedVideo {
    /// The wallpaper without sound, once or several times.
    let timeline: AVComposition
    /// How each frame is drawn: which part of the picture, how large, and the crossfade.
    let drawing: AVVideoComposition
    let timing: VideoEdit.Timing

    /// The wallpaper as it will be exported.
    @concurrent
    static func finished(_ edit: VideoEdit, of file: URL, details: VideoFile.Details) async throws -> EditedVideo {
        let size = CGSize(width: details.width, height: details.height)
        return try await make(edit, of: file, details: details, crop: edit.crop(of: size), size: edit.outputSize(of: size))
    }

    /// The same frames, small and many times in a row.
    ///
    /// - Parameters:
    ///   - isCropped: False shows the whole picture, so that the user can still move the part that is used.
    ///   - longestSide: In pixels. A smaller picture is easier on the Mac.
    ///   - seconds: The repetitions fill about this time.
    @concurrent
    static func small(
        _ edit: VideoEdit, of file: URL, details: VideoFile.Details, isCropped: Bool, longestSide: Double,
        lasting seconds: Double = 0
    ) async throws -> EditedVideo {
        let size = CGSize(width: details.width, height: details.height)
        let crop = isCropped ? edit.crop(of: size) : CGRect(origin: .zero, size: size)
        let scale = min(1, longestSide / max(crop.width, crop.height))
        func even(_ value: Double) -> Double { max((value * scale / 2).rounded() * 2, 2) }
        return try await make(
            edit, of: file, details: details, crop: crop, size: CGSize(width: even(crop.width), height: even(crop.height)),
            repetitions: min(max(Int((seconds / max(edit.length, 0.1)).rounded(.up)), 1), 300)
        )
    }

    private static func make(
        _ edit: VideoEdit, of file: URL, details: VideoFile.Details, crop: CGRect, size: CGSize, repetitions: Int = 1
    ) async throws -> EditedVideo {
        let timing = edit.timing(frameDuration: details.frameDuration, total: details.duration)
        return try await VideoFile.reading(file) { _, track in
            let (range, naturalSize, turn) = try await track.load(.timeRange, .naturalSize, .preferredTransform)
            let timeline = AVMutableComposition()

            /// Puts frames of the original at the beginning of each repetition, in a track of their own.
            func place(_ frames: Range<Int>) throws -> CMPersistentTrackID {
                guard let target = timeline.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { throw VideoFile.Problem.unreadable(file: file.lastPathComponent) }
                func time(_ frames: Double) -> CMTime { CMTimeMultiplyByFloat64(details.frameDuration, multiplier: frames) }
                // A little late, so that no moment lies exactly between two frames, where rounding would decide
                // which one is shown. With this share of a frame, that holds for all speeds.
                let start = range.start + time(Double(timing.firstFrame) + Double(frames.lowerBound) * timing.step + 0.375)
                let wanted = CMTimeRange(start: start, duration: time(Double(frames.count) * timing.step))
                let available = wanted.intersection(range), share = available.duration.seconds / wanted.duration.seconds
                let shown = CMTimeMultiplyByFloat64(timing.frameDuration, multiplier: Double(frames.count) * share)
                for repetition in 0..<repetitions {
                    let time = CMTimeMultiply(timing.duration, multiplier: Int32(repetition))
                    if time > target.timeRange.end { target.insertEmptyTimeRange(CMTimeRange(start: target.timeRange.end, end: time)) }
                    try target.insertTimeRange(available, of: track, at: time)
                    target.scaleTimeRange(CMTimeRange(start: time, duration: available.duration), toDuration: shown)
                }
                return target.trackID
            }

            // The file may store the picture turned or mirrored. After that it can lie anywhere.
            let shown = CGRect(origin: .zero, size: naturalSize).applying(turn)
            let placement = turn.concatenating(CGAffineTransform(translationX: -shown.minX - crop.minX, y: -shown.minY - crop.minY))
                .concatenating(CGAffineTransform(scaleX: size.width / crop.width, y: size.height / crop.height))
            func layer(_ track: CMPersistentTrackID) -> AVVideoCompositionLayerInstruction.Configuration {
                var layer = AVVideoCompositionLayerInstruction.Configuration(trackID: track)
                layer.setTransform(placement, at: .zero)
                return layer
            }

            let main = try place(0..<timing.frames)
            // The frames after the last one lie on top of the first ones and disappear. So the last frame is
            // followed by exactly the picture that came next in the original.
            let end = timing.fadeFrames > 0 ? try place(timing.frames..<timing.frames + timing.fadeFrames) : nil
            let fadeDuration = CMTimeMultiply(timing.frameDuration, multiplier: Int32(timing.fadeFrames))
            let instructions = (0..<repetitions).flatMap { repetition in
                let time = CMTimeMultiply(timing.duration, multiplier: Int32(repetition))
                let fade = CMTimeRange(start: time, duration: fadeDuration)
                var instructions = [AVVideoCompositionInstruction(configuration: .init(
                    layerInstructions: [.init(configuration: layer(main))],
                    timeRange: CMTimeRange(start: fade.end, end: time + timing.duration)
                ))]
                if let end {
                    var end = layer(end)
                    end.addOpacityRamp(.init(timeRange: fade, start: 1, end: 0))
                    instructions.insert(AVVideoCompositionInstruction(configuration: .init(
                        layerInstructions: [.init(configuration: end), .init(configuration: layer(main))], timeRange: fade
                    )), at: 0)
                }
                return instructions
            }

            guard let finished = timeline.copy() as? AVComposition else {
                throw VideoFile.Problem.unreadable(file: file.lastPathComponent)
            }
            return EditedVideo(timeline: finished, drawing: AVVideoComposition(configuration: .init(
                // Bright HDR videos are brought into the range of normal ones. On a desktop they would dazzle.
                colorPrimaries: AVVideoColorPrimaries_ITU_R_709_2,
                colorTransferFunction: AVVideoTransferFunction_ITU_R_709_2,
                colorYCbCrMatrix: AVVideoYCbCrMatrix_ITU_R_709_2,
                frameDuration: timing.frameDuration, instructions: instructions, renderSize: size,
                sourceTrackIDForFrameTiming: kCMPersistentTrackID_Invalid
            )), timing: timing)
        }
    }
}
