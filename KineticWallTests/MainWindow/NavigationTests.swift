import AppKit
import Testing
@testable import KineticWall

@MainActor
struct NavigationTests {
    @Test func startsInTheLibraryAndRemembersThePage() {
        let defaults = TemporaryDefaults()
        let navigation = Navigation(defaults: defaults)
        #expect(navigation.page == .library)
        navigation.page = .favorites
        #expect(Navigation(defaults: defaults).page == .favorites)

        // "browse" was a page until Phase 8.
        for unknown in ["a page from the future", "browse"] {
            defaults.set(unknown, forKey: "page")
            #expect(Navigation(defaults: defaults).page == .library)
        }
    }

    @Test func goingBackTooOftenIsHarmless() {
        let navigation = Navigation(defaults: TemporaryDefaults())
        navigation.path = [.wallpaper(.sample("one")), .wallpaper(.sample("two"))]
        for left in [1, 0, 0] {
            navigation.goBack()
            #expect(navigation.path.count == left)
        }
    }

    @Test func welcomesOnlyOnce() {
        let defaults = TemporaryDefaults()
        // Someone who was welcomed by a version without a tour.
        defaults.set(true, forKey: "wasWelcomed")
        let first = Navigation(defaults: defaults)
        first.welcomeIfNew()
        #expect(first.isWelcoming)
        let quitTooEarly = Navigation(defaults: defaults)
        quitTooEarly.welcomeIfNew()
        #expect(quitTooEarly.isWelcoming)
        quitTooEarly.endWelcome()

        let second = Navigation(defaults: defaults)
        second.welcomeIfNew()
        #expect(!second.isWelcoming)
        second.welcome()
        #expect(second.isWelcoming, "The Help menu opens it any time")
    }

    @Test func theTourVisitsEveryPageAndEndsInTheLibrary() {
        let navigation = Navigation(defaults: TemporaryDefaults())
        navigation.path = [.wallpaper(.sample("one"))]
        navigation.moveTour(by: 1)
        #expect(navigation.tour == nil, "It has to be started")
        navigation.startTour()
        var pages: [Page] = []
        for stop in TourStop.all {
            #expect(navigation.tour == stop && navigation.path.isEmpty)
            if let page = stop.page {
                #expect(navigation.page == page)
                pages.append(page)
            }
            navigation.moveTour(by: 1)
        }
        #expect(pages == Page.allCases)
        #expect(navigation.tour == nil && navigation.page == .library)
    }

    @Test func theTourCanGoBackAndBeLeft() {
        let navigation = Navigation(defaults: TemporaryDefaults())
        navigation.startTour()
        navigation.moveTour(by: -1)
        #expect(navigation.tour == TourStop.all[0])
        navigation.moveTour(by: 2)
        navigation.moveTour(by: -1)
        #expect(navigation.tour == TourStop.all[1] && navigation.page == TourStop.all[1].page)
        // With the View menu, for example.
        navigation.page = .creator
        #expect(navigation.tour == nil)
        navigation.startTour()
        navigation.endTour()
        #expect(navigation.tour == nil && navigation.page == TourStop.all[0].page)
    }

    @Test func everyStopIsExplainedWithSymbolsThatExist() {
        for stop in TourStop.all {
            let guide = stop.guide
            #expect(!guide.title.isEmpty && !guide.summary.isEmpty)
            for symbol in [guide.symbol] + guide.tips.map(\.symbol) {
                #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
            }
        }
        for kind in Service.Kind.allCases {
            #expect(NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) != nil, "\(kind.symbol)")
            #expect(!kind.title.isEmpty && !kind.summary.isEmpty)
        }
    }

    @Test func anotherPageClosesTheDetails() {
        let navigation = Navigation(defaults: TemporaryDefaults())
        navigation.path = [.wallpaper(.sample("one"))]
        navigation.page = .library
        #expect(navigation.path.count == 1, "The page stays the same")
        navigation.page = .favorites
        #expect(navigation.path.isEmpty)
    }
}

@MainActor
struct ShowingTests {
    @Test func aWallpaperOpensInTheLibraryFromAnywhere() {
        let navigation = Navigation(defaults: TemporaryDefaults()), wallpaper = Wallpaper.sample("one")
        navigation.page = .discover
        navigation.show(wallpaper)
        #expect(navigation.page == .library && navigation.path == [.wallpaper(wallpaper)])
    }
}

/// Opening videos in the Creator, and what happens after saving.
@MainActor
struct CreatorNavigationTests {
    private let temporary: TemporaryLibrary
    private let navigation = Navigation(defaults: TemporaryDefaults())
    private let wide = Display.pretend("wide", slot: 0, size: CGSize(width: 320, height: 180))
    private let tall = Display.pretend("tall", slot: 1, size: CGSize(width: 180, height: 320))

    init() throws { temporary = try TemporaryLibrary() }

    @Test func theWallpaperGetsTheShapeOfTheDisplay() async throws {
        let file = try await temporary.clip("clip.mov")
        await navigation.edit(file, for: tall)
        #expect(navigation.page == .creator && navigation.editor?.file == file)
        #expect(navigation.editor?.edit.aspectRatio == 180.0 / 320)
        await navigation.edit(file, for: wide)
        #expect(navigation.editor?.edit.aspectRatio == nil, "It has this shape already")
        await navigation.edit(file, for: nil)
        #expect(navigation.editor?.edit.aspectRatio == nil)
    }

    @Test func aFileThatCannotBeUsedIsReported() async throws {
        let file = temporary.folder.root.appending(path: "broken.mov")
        try Data("no video".utf8).write(to: file)
        await navigation.edit(file, for: wide)
        #expect(navigation.editorProblem?.contains("“broken.mov” can’t be played") == true)
        #expect(navigation.editor == nil && navigation.page == .library)
    }

    @Test func aCopyStartsWithTheDescriptionOfTheWallpaper() async throws {
        let library = temporary.library, original = try #require(await library.add([temporary.clip("clip.mov")]).first)
        (original.title, original.creator, original.style, original.mood) = ("Lake", "Ana", .nature, .calm)
        await navigation.edit(original, in: library, for: wide)
        let editor = try #require(navigation.editor)
        #expect(editor.title == "Lake" && editor.creator == "Ana" && editor.style == .nature && editor.mood == .calm)

        editor.edit.setSpeed(0.5, total: 0.5)
        await navigation.saveEdit(to: library)
        #expect(temporary.titles == ["Lake", "Lake"] && library.count == 2)
        #expect(original.duration == 0.5, "The original stays as it is")
        guard case .wallpaper(let copy)? = navigation.path.first else { throw CancellationError() }
        #expect(copy !== original && copy.duration == 1 && navigation.path.count == 1, "The new one is open")
        #expect(navigation.editor === editor, "It can be changed and saved once more")
    }

    @Test func whileSavingTheUserCanGoSomewhereElse() async throws {
        let file = try await temporary.clip("clip.mov") { $0.frameCount = 200 }
        await navigation.edit(file, for: wide)
        let editor = try #require(navigation.editor), saving = Task { await navigation.saveEdit(to: temporary.library) }
        try await eventually("It is under way") { editor.progress ?? 0 > 0 }

        await navigation.edit(file, for: wide)
        #expect(navigation.editorProblem != nil && navigation.editor === editor, "Another video has to wait")

        navigation.page = .favorites
        await saving.value
        #expect(temporary.library.count == 1)
        #expect(navigation.page == .favorites && navigation.path.isEmpty, "Nothing opens by itself")
    }
}

@MainActor
struct PlayingTileTests {
    @Test func aNewTileStopsTheOneBefore() {
        let playingTile = PlayingTile()
        var stopped: [String] = []
        playingTile.replace { stopped.append("first") }
        #expect(stopped.isEmpty)
        playingTile.replace { stopped.append("second") }
        #expect(stopped == ["first"])
        playingTile.replace { stopped.append("third") }
        #expect(stopped == ["first", "second"])
    }
}

@MainActor
struct WallpaperTextTests {
    @Test(arguments: [
        (3840, 2160, "4K"), (2160, 3840, "4K"), (7680, 4320, "8K"), (1920, 1080, "1080p"),
        (2560, 1440, "1440p"), (1280, 720, "720p"), (3440, 1440, "1440p"), (1080, 1920, "1080p"),
    ])
    func sizesHaveTheirUsualNames(width: Int, height: Int, name: String) {
        #expect(Wallpaper.sample("x", width: width, height: height).resolutionText == name)
    }

    @Test func durationsAreReadable() {
        #expect(Wallpaper.sample("x", duration: 0.5).durationText == "0:01")
        #expect(Wallpaper.sample("x", duration: 12.4).durationText == "0:12")
        #expect(Wallpaper.sample("x", duration: 754).durationText == "12:34")
        #expect(Wallpaper.sample("x", duration: 3725).durationText == "1:02:05")
    }

    @Test(arguments: [(0, "0:00.00"), (3.07, "0:03.07"), (1.999, "0:02.00"), (59.996, "1:00.00"), (83.5, "1:23.50"), (3725.25, "1:02:05.25")])
    func preciseTimesHaveHundredths(seconds: Double, text: String) {
        #expect(preciseTimeText(seconds) == text)
    }

    @Test func everyTraitHasADifferentName() {
        #expect(Set(WallpaperStyle.allCases.map(\.title)).count == WallpaperStyle.allCases.count)
        #expect(Set(Mood.allCases.map(\.title)).count == Mood.allCases.count)
        #expect(Set(ColorFamily.allCases.map(\.title)).count == ColorFamily.allCases.count)
        #expect(Set(ResolutionClass.allCases.map(\.title)).count == ResolutionClass.allCases.count)
        #expect(Set(Page.allCases.map(\.title)).count == Page.allCases.count)
    }
}
