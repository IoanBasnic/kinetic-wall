import AVFoundation

// Writes the two 4K clips used to check playback by hand. Run Scripts/make-test-videos.sh.

guard CommandLine.arguments.count == 2 else {
    print("usage: make-test-videos <folder>")
    exit(64)
}
let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let clips: [(name: String, video: TestVideo)] = [
    ("blue-4k.mov", TestVideo()),
    // Sound that outlasts the picture, as in many real clips. It must not be heard or delay the loop.
    ("green-4k-with-sound.mov", TestVideo(
        firstFrameNumber: 1000,
        background: CGColor(red: 0.04, green: 0.30, blue: 0.20, alpha: 1),
        soundDuration: 4.4
    )),
]

for clip in clips {
    let url = folder.appending(path: clip.name)
    try await clip.video.write(to: url)

    let asset = AVURLAsset(url: url)
    for track in try await asset.load(.tracks) {
        let (size, rate, range, formats) = try await track.load(.naturalSize, .nominalFrameRate, .timeRange, .formatDescriptions)
        let codec = formats.first.map { "\($0.mediaSubType)" } ?? "?"
        print(clip.name, track.mediaType.rawValue, codec, "\(Int(size.width))x\(Int(size.height))", "\(rate) fps", "\(range.duration.seconds) s")
    }
}
