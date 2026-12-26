import SwiftUI
import UniformTypeIdentifiers

struct MainWindow: View {
    /// Also names the saved position. The window of the first versions was called "main" and much smaller.
    static let id = "library"

    @Environment(Navigation.self) private var navigation
    @Environment(Library.self) private var library
    @Environment(WallpaperEngine.self) private var engine
    @Environment(Connections.self) private var connections
    @Environment(LockScreen.self) private var lockScreen
    @State private var isDropTarget = false
    /// What the user chose in the welcome.
    @State private var beginning: WelcomeView.Beginning?
    @State private var columns = NavigationSplitViewVisibility.all
    /// Where the entries of the sidebar are, for the tour.
    @State private var entries: [Page: CGRect] = [:]

    var body: some View {
        @Bindable var navigation = navigation
        @Bindable var lockScreen = lockScreen
        NavigationSplitView(columnVisibility: $columns) {
            List(Page.allCases, selection: $navigation.page) { page in
                Label(page.title, systemImage: page.symbol)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { entries[page] = $0 }
                    .help(page.summary)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 260)
        } detail: {
            NavigationStack(path: $navigation.path) {
                withActivityBar(content)
                    .toolbar { InfoButton(page: navigation.page) }
                    .navigationDestination(for: Destination.self) { withActivityBar(page($0)) }
            }
        }
        .accessibilityHidden(navigation.tour != nil)
        .overlay {
            if let stop = navigation.tour {
                TourView(stop: stop, target: columns == .detailOnly ? nil : stop.page.flatMap { entries[$0] }) { beginning in
                    navigation.endTour()
                    begin(beginning)
                }
            }
        }
        .onChange(of: navigation.tour == nil) { if navigation.tour != nil { columns = .all } }
        .frame(minWidth: 720, minHeight: 460)
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 4).padding(4).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { files, _ in
            // In the Creator, a video is meant to be edited.
            if navigation.page == .creator, let file = files.first {
                Task { await navigation.edit(file, for: engine.displays.first) }
            } else {
                add(files)
            }
        }
        .onDropSessionUpdated { session in
            switch session.phase {
            case .entering, .active: isDropTarget = true
            default: isDropTarget = false
            }
        }
        .fileImporter(
            isPresented: $navigation.isChoosingVideos,
            allowedContentTypes: [.mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: true
        ) { result in
            // Failure here only means that no file was chosen.
            if case .success(let files) = result { add(files) }
        }
        .sheet(isPresented: Binding(get: { navigation.isWelcoming }, set: { if !$0 { navigation.endWelcome() } }), onDismiss: beginAfterWelcome) {
            WelcomeView { beginning in
                self.beginning = beginning
                navigation.endWelcome()
            }
        }
        .sheet(isPresented: $lockScreen.isGuiding) { LockScreenGuide() }
        .modifier(DeleteDialog())
        .modifier(RestartQuestion())
        .modifier(ProblemAlert())
        // The app keeps running for weeks after its window was closed.
        .onDisappear {
            library.thumbnails.removeFromMemory()
            connections.forgetResults()
        }
    }

    /// Each page needs a bar of its own. On the Mac, a page that is opened covers everything around the first one.
    private func withActivityBar(_ page: some View) -> some View {
        VStack(spacing: 0) {
            page
            ActivityBar()
        }
    }

    @ViewBuilder private var content: some View {
        switch navigation.page {
        case .screens: ScreensPage()
        case .library: WallpaperGrid(page: .library)
        case .favorites: WallpaperGrid(page: .favorites)
        case .playlists: PlaylistsPage()
        case .creator: CreatorPage()
        case .discover: DiscoverPage()
        case .connectors: ConnectorsPage()
        }
    }

    @ViewBuilder private func page(_ destination: Destination) -> some View {
        switch destination {
        case .wallpaper(let wallpaper): WallpaperDetails(wallpaper: wallpaper).id(wallpaper.id)
        case .playlist(let playlist): PlaylistEditor(playlist: playlist).id(playlist.id)
        case .connection(let id): ConnectionPage(id: id).id(id)
        case .remote(let wallpaper, let id): RemoteDetails(wallpaper: wallpaper, connectionID: id).id(wallpaper.id)
        }
    }

    /// macOS can open the next dialog only when the welcome is gone.
    private func beginAfterWelcome() {
        if let beginning { begin(beginning) }
        beginning = nil
    }

    private func begin(_ beginning: WelcomeView.Beginning) {
        switch beginning {
        case .tour: navigation.startTour()
        case .scenes: navigation.page = .discover
        case .connectors: navigation.page = .connectors
        case .videos:
            navigation.page = .library
            navigation.isChoosingVideos = true
        }
    }

    private func add(_ files: [URL]) {
        guard !files.isEmpty else { return }
        navigation.page = .library
        navigation.path = []
        Task { _ = await library.add(files) }
    }
}

/// Shows on every page what is being added, saved or downloaded. Reads the progress itself. Otherwise each step would
/// update the whole window.
private struct ActivityBar: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation
    @Environment(Downloads.self) private var downloads

    var body: some View {
        VStack(spacing: 0) {
            if !downloads.all.isEmpty { DownloadBar().activityBar() }
            if let editor = navigation.editor, let progress = editor.progress {
                HStack(alignment: .bottom, spacing: 14) {
                    ProgressView(value: progress) { Text("Saving “\(editor.title)”…").lineLimit(1) }
                    Button("Cancel", action: editor.cancelSaving)
                }
                .activityBar()
            } else if downloads.all.isEmpty, let progress = library.progress {
                ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                    Text("Adding \(min(progress.done + 1, progress.total)) of \(progress.total)…")
                }
                .activityBar()
            }
        }
    }
}

extension View {
    fileprivate func activityBar() -> some View {
        padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
    }
}

private struct DeleteDialog: ViewModifier {
    @Environment(Navigation.self) private var navigation
    @Environment(Library.self) private var library
    @Environment(Connections.self) private var connections

    func body(content: Content) -> some View {
        content.confirmationDialog(
            title,
            isPresented: Binding(
                get: { navigation.itemToDelete != nil }, set: { if !$0 { navigation.itemToDelete = nil } }
            ),
            presenting: navigation.itemToDelete
        ) { item in
            switch item {
            case .wallpaper(let wallpaper):
                Button(wallpaper.isScene ? "Delete Scene" : "Move to Trash", role: .destructive) {
                    close(item)
                    library.delete(wallpaper)
                }
            case .playlist(let playlist):
                Button("Delete Playlist", role: .destructive) {
                    close(item)
                    library.delete(playlist)
                }
            case .connection(let id):
                Button("Remove Connector", role: .destructive) {
                    // Also closes what was found in it.
                    navigation.path = []
                    Task { if let connection = connections[id] { await connections.remove(connection) } }
                }
            case .remote: EmptyView()
            }
        } message: { item in
            switch item {
            case .wallpaper(let wallpaper) where wallpaper.isScene: Text("You can add this scene again from the Discover page.")
            case .wallpaper: Text("The library’s copy of the video goes to the Trash. The file you added stays where it is.")
            case .playlist: Text("Its wallpapers stay in your library.")
            case .connection: Text("Wallpapers that you downloaded stay in your library. The key is deleted from your keychain.")
            case .remote: EmptyView()
            }
        }
    }

    private var title: LocalizedStringKey {
        switch navigation.itemToDelete {
        case .wallpaper(let wallpaper): "Delete “\(wallpaper.title)”?"
        case .playlist(let playlist): "Delete “\(playlist.name)”?"
        case .connection(let id): "Remove “\(connections[id]?.name ?? "")”?"
        case .remote, nil: ""
        }
    }

    /// Its page must be gone before the item is.
    private func close(_ item: Destination) {
        navigation.path.removeAll { $0 == item }
    }
}

/// Asks after an update of the app. Otherwise the user would have to find out why the Lock Screen is grey or outdated.
private struct RestartQuestion: ViewModifier {
    @Environment(LockScreen.self) private var lockScreen
    @Environment(Navigation.self) private var navigation

    func body(content: Content) -> some View {
        // One thing after the other: first the welcome and the tour.
        let isDue = lockScreen.needsRestart && !navigation.isWelcoming && navigation.tour == nil
        content.alert("Refresh the Lock Screen?", isPresented: Binding(get: { isDue }, set: { _ in })) {
            Button("Refresh", action: lockScreen.restartService).keyboardShortcut(.defaultAction)
            Button("Not Now", role: .cancel, action: lockScreen.skipRestart)
        } message: {
            Text("""
                \(AppInfo.name) was updated. For the Lock Screen, macOS uses the version before until its wallpaper service \
                starts again. That takes a second, and your windows stay as they are.
                """)
        }
    }
}

/// Tells the user what went wrong, in one alert for everything that happened at the same time.
private struct ProblemAlert: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(WallpaperEngine.self) private var engine
    @Environment(Navigation.self) private var navigation
    private static let longest = 6

    func body(content: Content) -> some View {
        let problems = library.problems + [navigation.editorProblem, navigation.editor?.problem, engine.problem].compactMap(\.self)
        content.alert(
            problems.count == 1 && engine.problem != nil ? "This Wallpaper Can’t Be Shown" : "Something Went Wrong",
            isPresented: Binding(get: { !problems.isEmpty }, set: { if !$0 { dismiss() } })
        ) {
            Button("OK", action: dismiss)
        } message: {
            let more = problems.count - Self.longest
            Text(problems.prefix(Self.longest).joined(separator: "\n\n") + (more > 0 ? "\n\n" + String(localized: "And \(more) more.") : ""))
        }
    }

    private func dismiss() {
        library.dismissProblems()
        navigation.editorProblem = nil
        navigation.editor?.dismissProblem()
        engine.dismissProblem()
    }
}
