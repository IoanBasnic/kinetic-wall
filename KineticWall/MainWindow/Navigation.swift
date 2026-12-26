import Foundation
import Observation

/// The entries in the sidebar.
enum Page: String, CaseIterable, Identifiable {
    case screens, discover, connectors, library, favorites, playlists, creator

    var id: Self { self }

    var title: String {
        switch self {
        case .screens: String(localized: "My Screens")
        case .discover: String(localized: "Discover")
        case .connectors: String(localized: "Connectors")
        case .library: String(localized: "Library")
        case .favorites: String(localized: "Favorites")
        case .playlists: String(localized: "Playlists")
        case .creator: String(localized: "Creator")
        }
    }

    var symbol: String {
        switch self {
        case .screens: "display"
        case .discover: "sparkles"
        case .connectors: "cable.connector"
        case .library: "photo.on.rectangle.angled"
        case .favorites: "heart"
        case .playlists: "list.and.film"
        case .creator: "wand.and.stars"
        }
    }
}

/// What can open on top of a page.
enum Destination: Hashable {
    case wallpaper(Wallpaper)
    case playlist(Playlist)
    /// By its identifier, because its name can change while it is open.
    case connection(UUID)
    /// Something that was found in a connection.
    case remote(RemoteWallpaper, UUID)
}

/// Where the user is in the main window. Menu commands use it as well.
@Observable
final class Navigation {
    /// Remembered between launches.
    var page: Page {
        didSet {
            guard page != oldValue else { return }
            path = []
            // The user has gone somewhere else, for example with the View menu.
            if let tour, tour.page != page { self.tour = nil }
            defaults.set(page.rawValue, forKey: Self.pageKey)
        }
    }
    /// What is open on top of the page, the last one visible.
    var path: [Destination] = []
    var isChoosingVideos = false
    /// Whether the welcome is open.
    private(set) var isWelcoming = false
    /// What the guided tour explains right now.
    private(set) var tour: TourStop?
    /// Set while the user is asked whether to delete it.
    var itemToDelete: Destination?

    /// The video that is open in the Creator. It stays open while the user looks at other pages.
    var editor: VideoEditor?
    /// Why a video can't be opened in the Creator.
    var editorProblem: String?

    @ObservationIgnored private let defaults: UserDefaults
    private static let pageKey = "page"
    /// The first versions had a welcome without a tour. So everyone sees the new one once.
    private static let wasWelcomedKey = "wasOfferedTour"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        page = defaults.string(forKey: Self.pageKey).flatMap(Page.init) ?? .library
    }

    /// Closes what is open on top of the page. Can be called too often, for example while a key is held down.
    func goBack() { _ = path.popLast() }

    // MARK: - Welcome

    func welcome() { isWelcoming = true }

    /// Welcomes the user, but only once.
    func welcomeIfNew() {
        if !defaults.bool(forKey: Self.wasWelcomedKey) { welcome() }
    }

    func endWelcome() {
        isWelcoming = false
        defaults.set(true, forKey: Self.wasWelcomedKey)
    }

    // MARK: - Tour

    func startTour() { visit(TourStop.all[0]) }

    /// Goes on, or back. After the last stop, the tour is over and the user is in the library.
    func moveTour(by count: Int) {
        guard let tour, let index = TourStop.all.firstIndex(of: tour) else { return }
        if index + count >= TourStop.all.count {
            endTour()
            page = .library
        } else {
            visit(TourStop.all[max(0, index + count)])
        }
    }

    func endTour() { tour = nil }

    private func visit(_ stop: TourStop) {
        tour = stop
        if let page = stop.page {
            self.page = page
            path = []
        }
    }

    // MARK: - Library

    /// Opens a wallpaper in the library.
    func show(_ wallpaper: Wallpaper) {
        page = .library
        path = [.wallpaper(wallpaper)]
    }

    // MARK: - Creator

    /// Opens a video in the Creator.
    ///
    /// - Parameter display: The wallpaper gets the shape of this display.
    func edit(_ file: URL, for display: Display?) async {
        do {
            let details = try await VideoFile.details(of: file)
            guard editor?.progress == nil else {
                editorProblem = String(localized: "A wallpaper is still being saved. Wait until it is finished, or cancel it.")
                return
            }
            // A video that nearly has the shape of the display doesn't have to be cropped.
            let isClose = display.map { abs(Double(details.width) / Double(details.height) / $0.shape - 1) < 0.01 } ?? true
            editor = VideoEditor(file: file, details: details, aspectRatio: isClose ? nil : display?.shape)
            page = .creator
            path = []
        } catch {
            editorProblem = error.localizedDescription
        }
    }

    /// Opens a wallpaper of the library in the Creator. The result will be another one.
    func edit(_ wallpaper: Wallpaper, in library: Library, for display: Display?) async {
        let file = library.file(of: wallpaper)
        let (title, creator, style, mood) = (wallpaper.title, wallpaper.creator, wallpaper.style, wallpaper.mood)
        await edit(file, for: display)
        guard let editor, editor.file == file, editor.progress == nil else { return }
        (editor.title, editor.creator, editor.style, editor.mood) = (title, creator, style, mood)
    }

    /// Saves the wallpaper that is open in the Creator, and shows it.
    func saveEdit(to library: Library) async {
        guard let editor, let wallpaper = await editor.save(to: library) else { return }
        // By now, the user may be busy with something else.
        if page == .creator, path.isEmpty, self.editor === editor { path = [.wallpaper(wallpaper)] }
    }
}
