// Photographs the real interface of the app for the README: interface WORK
//
// It shows the app's own views with a pretend library. The windows lie outside of the screen except for two points, so
// that macOS draws them without anybody seeing them. An app may photograph its own windows without a permission.

import AppKit
import AVFoundation
import ObjectiveC
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
@testable import KineticWall

let work = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let landscapes = work.appending(path: "landscapes"), pieces = work.appending(path: "pieces")

func say(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }
func fail(_ text: String) -> Never { say("interface: " + text); exit(1) }
func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

// MARK: - What is shown

struct Sample: Decodable {
    let title: String
    let mood: String
    let seconds: Int
}

/// Makes a video out of pictures. They stay on the screen for a while each, because nobody sees them move.
func film(_ pictures: [URL], framesPerSecond: Int32, to file: URL) async throws {
    guard let first = NSImage(contentsOf: pictures[0])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail("\(pictures[0].path) is missing") }
    let size = (width: first.width, height: first.height), writer = try AVAssetWriter(outputURL: file, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
        AVVideoCompressionPropertiesKey: [AVVideoQualityKey: 0.86],
    ])
    let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
    ])
    writer.add(input)
    guard writer.startWriting(), let pool = frames.pixelBufferPool else { fail("\(file.lastPathComponent): \(String(describing: writer.error))") }
    writer.startSession(atSourceTime: .zero)
    var last: (url: URL, buffer: CVPixelBuffer)?
    for (index, picture) in pictures.enumerated() {
        while !input.isReadyForMoreMediaData { await pause(0.002) }
        if last?.url != picture {
            var new: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &new)
            guard let new, let image = NSImage(contentsOf: picture)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail("\(picture.path) can't be read") }
            CVPixelBufferLockBaseAddress(new, [])
            CGContext(
                data: CVPixelBufferGetBaseAddress(new), width: size.width, height: size.height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(new), space: CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )?.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            CVPixelBufferUnlockBaseAddress(new, [])
            last = (picture, new)
        }
        if let buffer = last?.buffer { frames.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: framesPerSecond)) }
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(pictures.count), timescale: framesPerSecond))
    await writer.finishWriting()
}

/// macOS always says yes, and nothing really happens.
final class PretendLockScreen: LockScreenProvider {
    var obstacle: String?
    var isChosen: Bool
    init(isChosen: Bool) { self.isChosen = isChosen }
    func watchChoice(_ action: @escaping @MainActor () -> Void) -> AnyObject? { self }
    func show(_ wish: LockScreenWish) async throws {}
    func clear() {}
    func restartService() throws {}
}

/// A display that exists only for the app. The wallpaper on it is far away from the real ones.
let display = Display(
    id: DisplayID(rawValue: "PRETEND"), name: "Built-in Display", frame: CGRect(x: 30_000, y: 0, width: 1728, height: 1117),
    usableFrame: CGRect(x: 30_000, y: 0, width: 1728, height: 1079)
)

// MARK: - Taking pictures

/// Stays where it is put, and draws finer than the screen.
final class PhotoWindow: NSWindow {
    var fineness: CGFloat = 2
    override var backingScaleFactor: CGFloat { fineness }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// Lets the windows look as if somebody was using them.
@MainActor func lookActive() {
    let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
    let names = ["isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance", "_hasActiveAppearance", "_hasActiveControls", "_hasKeyAppearance", "_hasMainAppearance"]
    for name in names {
        if let method = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) { method_setImplementation(method, imp_implementationWithBlock(yes)) }
    }
    if let method = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive)) { method_setImplementation(method, imp_implementationWithBlock(yes)) }
}

/// Now and then macOS refuses to take a picture, and does it a moment later.
@MainActor func patiently<Value>(_ work: () async throws -> Value) async throws -> Value {
    for _ in 0..<4 { if let value = try? await work() { return value }; await pause(1) }
    return try await work()
}

@MainActor func photograph(_ window: PhotoWindow, _ name: String, isDark: Bool, wait: Double, onceVisible: () -> Void = {}) async {
    window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    window.isReleasedWhenClosed = false
    window.ignoresMouseEvents = true
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    // Invisible until it is certain that it lies at the edge.
    let edge = (NSScreen.screens.map(\.frame.maxX).max() ?? 0) - 2
    window.alphaValue = 0
    window.setFrameOrigin(CGPoint(x: edge, y: 40))
    window.orderFrontRegardless()
    await pause(0.25)
    window.setFrameOrigin(CGPoint(x: edge, y: 40))
    guard window.frame.minX == edge else { fail("macOS has moved the window for “\(name)”") }
    window.alphaValue = 1
    onceVisible()
    await pause(wait * 0.7)
    // Otherwise the first text field looks as if somebody was typing.
    window.makeFirstResponder(nil)
    await pause(wait * 0.3)
    do {
        guard let target = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { fail("no window for “\(name)”") }
        let settings = SCStreamConfiguration()
        settings.width = Int(window.frame.width * 2)
        settings.height = Int(window.frame.height * 2)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        settings.captureResolution = .best
        settings.backgroundColor = .clear
        settings.shouldBeOpaque = false
        settings.colorSpaceName = CGColorSpace.sRGB
        let image = try await patiently { try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: settings) }
        guard let file = CGImageDestinationCreateWithURL(pieces.appending(path: "\(name).png") as CFURL, UTType.png.identifier as CFString, 1, nil) else { fail("can't write “\(name)”") }
        CGImageDestinationAddImage(file, image, nil)
        CGImageDestinationFinalize(file)
        say("\(name): \(image.width) × \(image.height)")
    } catch { fail("“\(name)”: \(error)") }
    window.contentViewController = nil
    window.contentView = nil
    window.close()
    // Its views have to be gone before the next ones appear. A preview belongs to only one of them.
    await pause(0.3)
}

/// A part of the interface without a background, drawn at four times its size.
@MainActor func piece(_ name: String, width: Double, height: Double, isDark: Bool, wait: Double = 1.1, _ view: some View) async {
    let window = PhotoWindow(contentRect: CGRect(x: 0, y: 0, width: width * 2, height: height * 2), styleMask: [.borderless], backing: .buffered, defer: false)
    window.fineness = 4
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.contentView = NSHostingView(rootView: view
        .scrollContentBackground(.hidden)
        .scrollIndicators(.never)
        .frame(width: width, height: height, alignment: .top)
        .scaleEffect(2, anchor: .topLeading)
        .frame(width: width * 2, height: height * 2, alignment: .topLeading))
    await photograph(window, name, isDark: isDark, wait: wait)
}

// MARK: - The pictures

/// Everything that the app's views expect around them.
@MainActor final class Studio {
    let library: Library
    let engine: WallpaperEngine
    let desktop: Desktop
    let lockScreen: LockScreen
    let navigation: Navigation
    let connections: Connections
    let downloads: Downloads
    private(set) var wallpapers: [String: Wallpaper] = [:]

    init(settings: UserDefaults, web: Web, isLockScreenChosen: Bool = true) throws {
        library = try Library(folder: .trial(in: work.appending(path: "library")))
        engine = WallpaperEngine(connectedDisplays: { [display] }, coveredDisplays: { _, _ in [] }, defaults: settings)
        // It is always the same time, so that the pictures are the same tomorrow.
        let noon = Calendar.current.date(bySettingHour: 12, minute: 34, second: 0, of: .now) ?? .now
        let player = PlaylistPlayer(clock: .init(now: { noon }, sleep: { _ in try await Task.sleep(for: .seconds(3600)) }), defaults: settings)
        desktop = Desktop(library: library, engine: engine, defaults: settings, player: player)
        let service = SystemWallpaper.Service(displays: { [] }, showsStillPictures: { true }, picture: { _ in nil }, set: { _, _ in })
        lockScreen = LockScreen(
            provider: PretendLockScreen(isChosen: isLockScreenChosen), defaults: settings,
            systemWallpaper: SystemWallpaper(defaults: settings, service: service), openSettings: {}
        )
        navigation = Navigation(defaults: settings)
        connections = Connections(defaults: settings, keychain: Keychain(load: { [:] }, save: { _ in }), web: web)
        downloads = Downloads(library: library, connections: connections)
    }

    subscript(title: String) -> Wallpaper {
        guard let wallpaper = wallpapers[title] else { fail("there is no wallpaper “\(title)”") }
        return wallpaper
    }

    func fill(with samples: [Sample], scenes: [WallpaperScene]) async throws {
        let films = work.appending(path: "films")
        try? FileManager.default.removeItem(at: films)
        try FileManager.default.createDirectory(at: films, withIntermediateDirectories: true)
        // One after the other, because the latest one is shown first.
        for sample in samples.reversed() {
            let name = sample.title.replacing(" ", with: "_"), file = films.appending(path: "\(name).mov")
            try await film(Array(repeating: landscapes.appending(path: "\(name).jpg"), count: sample.seconds), framesPerSecond: 1, to: file)
            guard let wallpaper = await library.add([file]).first else { fail("“\(sample.title)” wasn't added: \(library.problems)") }
            wallpaper.mood = Mood(rawValue: sample.mood)
            wallpaper.style = .nature
            wallpapers[wallpaper.title] = wallpaper
        }
        for scene in scenes.reversed() { if let wallpaper = await library.add(scene) { wallpapers[wallpaper.title] = wallpaper } }
        library.save()
    }

    func around(_ view: some View) -> some View {
        view.environment(navigation).environment(connections).environment(downloads).environment(lockScreen).desktop(desktop)
    }

    /// The whole window of the app.
    ///
    /// - Parameter start: The page that is open at first. The Creator shows no preview if the window begins with it.
    func window(
        _ name: String, width: Double = 1100, height: Double = 700, isDark: Bool, wait: Double = 1.4, _ page: Page, _ path: [Destination] = [],
        comingFrom start: Page? = nil
    ) async {
        navigation.page = start ?? page
        navigation.path = path
        let window = PhotoWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.toolbarStyle = .unified
        window.contentViewController = NSHostingController(rootView: around(MainWindow()))
        window.setContentSize(CGSize(width: width, height: height))
        await photograph(window, name, isDark: isDark, wait: wait) { [navigation] in navigation.page = page }
    }
}

@MainActor func takeAll() async throws {
    lookActive()
    try? FileManager.default.removeItem(at: pieces)
    try FileManager.default.createDirectory(at: pieces, withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: work.appending(path: "library"))
    if CommandLine.arguments.count > 2, let icon = NSImage(contentsOfFile: CommandLine.arguments[2]) { NSApp.applicationIconImage = icon }

    let name = "test.kineticwall.pictures.settings"
    guard let settings = UserDefaults(suiteName: name) else { fail("no settings") }
    settings.removePersistentDomain(forName: name)
    defer { settings.removePersistentDomain(forName: name) }
    settings.set(true, forKey: "showsOnLockScreen")
    settings.set(AppInfo.build, forKey: "lockScreenBuild")
    settings.set(true, forKey: "wasOfferedTour")

    let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: landscapes.deletingLastPathComponent().appending(path: "wallpapers.json")))
    let studio = try Studio(settings: settings, web: pretendStorage(samples))
    try await studio.fill(with: samples, scenes: WallpaperScene.allCases)
    let library = studio.library, desktop = studio.desktop, navigation = studio.navigation
    for title in ["Golden Hour", "Cabin at Night", "Fireflies"] { library.toggleFavorite(studio[title]) }

    let times = ["First Light": 6 * 60 + 30, "Clear Noon": 12 * 60, "Golden Hour": 17 * 60 + 30, "Cabin at Night": 22 * 60]
    let day = library.addPlaylist(named: "A Day in the Mountains", wallpapers: times.keys.map { studio[$0] })
    day.rule = .timeOfDay
    for (title, start) in times { for entry in day.entries where entry.wallpaper == studio[title].id { day.setStart(start, of: entry) } }
    day.sortByStart()
    let calm = library.addPlaylist(named: "Calm", mood: .calm)
    calm.rule = .interval(minutes: 60)
    let evenings = library.addPlaylist(named: "Slow Evenings", wallpapers: ["Last Light", "Violet Evening", "Blue Hour", "Northern Lights"].map { studio[$0] })
    evenings.isShuffled = true
    library.save()

    studio.engine.displaysDidChange()
    studio.lockScreen.followChoice()

    // MARK: Close-ups

    desktop.use(studio["Quiet Lake"], for: .desktop, studio.lockScreen)
    desktop.use(studio["Cabin at Night"], for: .lockScreen, studio.lockScreen)
    await piece("screens", width: 460, height: 350, isDark: false, studio.around(ScreensPage()))

    desktop.set(day.choice)
    await piece("times", width: 470, height: 500, isDark: false, studio.around(PlaylistEditor(playlist: day)))
    await piece("connectors", width: 470, height: 400, isDark: false, studio.around(ConnectorsPage()))
    let films = Connection(name: "Family Films", service: .s3(S3Settings(bucket: "family-films", folder: "mountains")))
    try await studio.connections.save(films, key: nil)
    await piece("guide", width: 380, height: 290, isDark: false, studio.around(GuideText(guide: TourStop.page(.library).guide).padding(20)))

    let calmOnes = ["Quiet Lake", "First Light", "Last Light", "Blue Hour", "Morning Fog", "Cabin at Night"].map { studio[$0] }
    await piece("mood", width: 650, height: 380, isDark: false, studio.around(VStack(spacing: 6) {
        FilterBar(filter: .constant(LibraryFilter(mood: .calm)), creators: [])
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(190), spacing: 20), count: 3), spacing: 22) {
            ForEach(calmOnes) { WallpaperTile(wallpaper: $0, playingTile: PlayingTile(), isSelected: false) {} }
        }
        .padding(.horizontal, 20)
    }))
    await piece("settings", width: 460, height: 700, isDark: true, wait: 1.6, studio.around(SettingsView()))

    desktop.use(studio["Color Drift"], for: .both, studio.lockScreen)
    await piece("scenes", width: 1010, height: 420, isDark: true, wait: 2.6, studio.around(DiscoverPage()))

    let evening = work.appending(path: "films/Evening_at_the_Lake.mov")
    let frames = try FileManager.default.contentsOfDirectory(at: landscapes.appending(path: "evening"), includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
    try await film(frames, framesPerSecond: 4, to: evening)
    await navigation.edit(evening, for: nil)
    guard let editor = navigation.editor else { fail("the Creator can't open its video: \(navigation.editorProblem ?? "")") }
    editor.style = .nature
    editor.mood = .calm
    editor.edit.setStart(1.75)
    editor.edit.setEnd(10.5, total: editor.details.duration)
    editor.edit.crossfade = 1
    await piece("creator", width: 1000, height: 606, isDark: true, wait: 3, studio.around(CreatorPage()))
    await piece("welcome", width: 480, height: 500, isDark: false, studio.around(WelcomeView { _ in }))

    // MARK: Whole windows

    desktop.use(studio["First Light"], for: .desktop, studio.lockScreen)
    desktop.use(studio["Cabin at Night"], for: .lockScreen, studio.lockScreen)
    await studio.window("window-library-day", isDark: false, .library)
    await studio.window("window-screens-day", isDark: false, .screens)
    await studio.window("window-connectors-day", isDark: false, .connectors)
    await studio.window("window-storage-day", isDark: false, wait: 2, .connectors, [.connection(films.id)])
    await studio.window("window-details-day", height: 672, isDark: false, .library, [.wallpaper(studio["Golden Hour"])])
    await studio.window("window-discover-day", isDark: false, wait: 2, .discover)
    await navigation.edit(evening, for: nil)
    navigation.editor?.edit = editor.edit
    await studio.window("window-creator-day", isDark: false, wait: 3.4, .creator, comingFrom: .library)
    desktop.set(day.choice)
    await studio.window("window-playlist-day", isDark: false, .playlists, [.playlist(day)])
    await studio.window("window-playlists-night", isDark: true, .playlists)
    desktop.use(studio["Violet Evening"], for: .both, studio.lockScreen)
    await studio.window("window-library-night", isDark: true, .library)
    await studio.window("window-favorites-night", isDark: true, .favorites)
    // The page has thrown its preview away when it was closed.
    await navigation.edit(evening, for: nil)
    navigation.editor?.edit = editor.edit
    await studio.window("window-creator-night", isDark: true, wait: 3.4, .creator, comingFrom: .library)
    await studio.window("window-discover-night", isDark: true, wait: 2.6, .discover)
    await studio.window("window-details-night", height: 672, isDark: true, wait: 2, .library, [.wallpaper(studio["Night Rain"])])
    desktop.use(studio["Northern Lights"], for: .desktop, studio.lockScreen)
    desktop.use(studio["Fireflies"], for: .lockScreen, studio.lockScreen)
    await studio.window("window-screens-night", isDark: true, wait: 2, .screens)
    navigation.startTour()
    navigation.moveTour(by: 5)
    await studio.window("window-tour-night", isDark: true, wait: 2, .playlists)
    navigation.endTour()
    studio.engine.show(PerDisplay())
}

/// Answers for the storage “Family Films”. Nothing uses the internet.
nonisolated func pretendStorage(_ samples: [Sample]) -> Web {
    let titles = ["Hut to Hut", "First Snow", "Swimming in June", "The Long Way Down", "Tea at the Lake", "Lanterns", "Rain on the Roof", "New Year"]
    let list = zip(titles, samples.reversed()).map { title, sample in
        "<Contents><Key>mountains/\(title).mov</Key><Size>\(sample.seconds * 1_870_000)</Size><LastModified>2026-08-14T10:00:00.000Z</LastModified></Contents>"
        + "<Contents><Key>mountains/\(title).jpg</Key><Size>240000</Size><LastModified>2026-08-14T10:00:00.000Z</LastModified></Contents>"
    }.joined()
    let pictures = Dictionary(uniqueKeysWithValues: zip(titles, samples.reversed()).map { ($0, $1.title.replacing(" ", with: "_") + ".jpg") })
    let folder = landscapes
    return Web(load: { request in
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { throw URLError(.badURL) }
        if url.pathExtension == "jpg", let picture = pictures[url.deletingPathExtension().lastPathComponent] { return (try Data(contentsOf: folder.appending(path: picture)), response) }
        return (Data("<ListBucketResult><IsTruncated>false</IsTruncated>\(list)</ListBucketResult>".utf8), response)
    }, download: { _, _, _ in throw URLError(.notConnectedToInternet) })
}

Task { @MainActor in
    do { try await takeAll() } catch { fail("\(error)") }
    exit(0)
}
NSApplication.shared.setActivationPolicy(.accessory)
NSApp.run()
