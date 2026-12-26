import SwiftData
import SwiftUI

/// The list of all playlists.
struct PlaylistsPage: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation
    @Query(sort: \Playlist.position) private var playlists: [Playlist]

    var body: some View {
        List {
            ForEach(playlists) { playlist in
                NavigationLink(value: Destination.playlist(playlist)) { PlaylistRow(playlist: playlist) }
                    .contextMenu {
                        DesktopItems(item: playlist.choice, title: "Play on Desktop")
                        Divider()
                        Button("Delete…", systemImage: "trash", role: .destructive) { navigation.itemToDelete = .playlist(playlist) }
                    }
            }
            .onMove(perform: move)
        }
        .overlay {
            if playlists.isEmpty {
                ContentUnavailableView {
                    Label("No Playlists", systemImage: Page.playlists.symbol)
                } description: {
                    Text("A playlist changes the wallpaper by itself: every few minutes, or at set times of the day.")
                } actions: {
                    newPlaylistMenu.fixedSize()
                }
            }
        }
        .navigationTitle(Page.playlists.title)
        .toolbar { newPlaylistMenu }
    }

    private var newPlaylistMenu: some View {
        Menu("New Playlist", systemImage: "plus") {
            Button("With Chosen Wallpapers") { create(named: String(localized: "New Playlist")) }
            Section("With All Wallpapers of a Mood") {
                ForEach(Mood.allCases, id: \.self) { mood in
                    Button(mood.title) { create(named: mood.title, mood: mood) }
                }
            }
        }
    }

    private func create(named name: String, mood: Mood? = nil) {
        navigation.path = [.playlist(library.addPlaylist(named: name, mood: mood))]
    }

    private func move(from source: IndexSet, to destination: Int) {
        var new = playlists
        new.move(fromOffsets: source, toOffset: destination)
        for (position, playlist) in new.enumerated() { playlist.position = position }
        library.save()
    }
}

private struct PlaylistRow: View {
    let playlist: Playlist
    @Environment(Library.self) private var library
    @Environment(Desktop.self) private var desktop

    var body: some View {
        let contents = library.contents(of: playlist), current = desktop.position(of: playlist)?.wallpaper
        HStack(spacing: 14) {
            SmallThumbnail(wallpaper: contents.first { $0.wallpaper.id == current }?.wallpaper ?? contents.first?.wallpaper)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).font(.headline)
                Text(summary(count: contents.count)).foregroundStyle(.secondary)
            }
            Spacer()
            if !desktop.displays(with: playlist.choice).isEmpty {
                Label("On the desktop", systemImage: "play.display").labelStyle(.iconOnly).foregroundStyle(.tint)
                    .help("On the desktop")
            }
        }
        .padding(.vertical, 6)
    }

    private func summary(count: Int) -> String {
        var parts = [String(localized: "\(count) wallpapers"), playlist.rule.title]
        if let mood = playlist.mood { parts.insert(String(localized: "Mood: \(mood.title)"), at: 0) }
        if playlist.isShuffled, playlist.rule != .timeOfDay { parts.append(String(localized: "Shuffled")) }
        return parts.joined(separator: " · ")
    }
}

/// A picture for a row in a list.
struct SmallThumbnail: View {
    let wallpaper: Wallpaper?
    @Environment(Library.self) private var library

    var body: some View {
        Group {
            if let wallpaper {
                WallpaperThumbnail(wallpaper: wallpaper, library: library).id(wallpaper.id)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(.rect(cornerRadius: 6))
    }
}

/// Adds a wallpaper to one of the playlists, for its context menu.
struct AddToPlaylistMenu: View {
    let wallpaper: Wallpaper
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation
    @Query(sort: \Playlist.position) private var playlists: [Playlist]

    var body: some View {
        Menu("Add to Playlist", systemImage: Page.playlists.symbol) {
            // The others fill themselves.
            ForEach(playlists.filter { $0.mood == nil }) { playlist in
                Button(playlist.name) {
                    playlist.add([wallpaper])
                    library.save()
                }
            }
            Divider()
            Button("New Playlist") {
                let playlist = library.addPlaylist(named: String(localized: "New Playlist"), wallpapers: [wallpaper])
                navigation.page = .playlists
                navigation.path = [.playlist(playlist)]
            }
        }
    }
}

extension Playlist.ChangeRule {
    /// The intervals to choose from, in minutes.
    static let intervals = [1, 5, 10, 15, 30, 60, 120, 240, 480, 720, 1440]

    var title: String {
        switch self {
        case .timeOfDay: String(localized: "At set times")
        case .interval(1): String(localized: "Every minute")
        case .interval(60): String(localized: "Every hour")
        case .interval(1440): String(localized: "Every day")
        case .interval(let minutes):
            String(localized: "Every \(Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide)))")
        }
    }
}
