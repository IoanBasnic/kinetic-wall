import SwiftData
import SwiftUI

/// Everything about one playlist: its wallpapers, and when they change.
struct PlaylistEditor: View {
    @Bindable var playlist: Playlist
    @Environment(Library.self) private var library
    @Environment(Desktop.self) private var desktop
    @Environment(Navigation.self) private var navigation
    @State private var isAdding = false

    var body: some View {
        VStack(spacing: 0) {
            settings
            Divider()
            if let mood = playlist.mood {
                MoodEntries(playlist: playlist, mood: mood)
            } else {
                ChosenEntries(playlist: playlist) { isAdding = true }
            }
        }
        .navigationTitle(playlist.name)
        .navigationSubtitle(status)
        .toolbar {
            if playlist.mood == nil {
                Button("Add Wallpapers…", systemImage: "plus") { isAdding = true }
            }
            Button("Delete…", systemImage: "trash") { navigation.itemToDelete = .playlist(playlist) }
            DesktopButton(item: playlist.choice, title: "Play on Desktop", currentTitle: "On the Desktop")
                .buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $isAdding) {
            WallpaperPicker { wallpapers in
                playlist.add(wallpapers)
                library.save()
            }
        }
        .onSubmit(finishEditing)
        .onDisappear(perform: finishEditing)
    }

    private var settings: some View {
        Form {
            TextField("Name", text: $playlist.name)
            Picker("Wallpapers", selection: saving($playlist.mood)) {
                Text("Chosen by hand").tag(Mood?.none)
                Divider()
                ForEach(Mood.allCases, id: \.self) { Text("All with the mood “\($0.title)”").tag(Mood?.some($0)) }
            }
            Picker("Change", selection: saving($playlist.rule)) {
                ForEach(intervals, id: \.self) { Text($0.title).tag($0) }
                if playlist.mood == nil {
                    Divider()
                    Text(Playlist.ChangeRule.timeOfDay.title).tag(Playlist.ChangeRule.timeOfDay)
                }
            }
            if playlist.rule != .timeOfDay {
                Toggle("Shuffle", isOn: saving($playlist.isShuffled))
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The usual intervals, and the current one if it is another.
    private var intervals: [Playlist.ChangeRule] {
        var rules = Playlist.ChangeRule.intervals.map { Playlist.ChangeRule.interval(minutes: $0) }
        if playlist.rule != .timeOfDay, !rules.contains(playlist.rule) { rules.append(playlist.rule) }
        return rules
    }

    private var status: String {
        guard !desktop.displays(with: playlist.choice).isEmpty else { return "" }
        guard let next = desktop.nextChange(of: playlist) else { return String(localized: "On the desktop") }
        return String(localized: "Next change at \(next, format: .dateTime.hour().minute())")
    }

    /// Changes from menus and switches apply at once.
    private func saving<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = $0; library.save() })
    }

    private func finishEditing() {
        guard !playlist.isDeleted, playlist.modelContext != nil else { return }
        if playlist.name.allSatisfy(\.isWhitespace) { playlist.name = String(localized: "New Playlist") }
        library.save()
    }
}

/// The wallpapers that the user has put into a playlist. They can be moved, removed and given a time.
private struct ChosenEntries: View {
    let playlist: Playlist
    let add: () -> Void
    @Environment(Library.self) private var library
    /// The row that the keyboard acts on.
    @State private var selection: UUID?

    var body: some View {
        let contents = library.contents(of: playlist), hasTimes = playlist.rule == .timeOfDay
        List(selection: $selection) {
            ForEach(contents, id: \.entry.id) { entry, wallpaper in
                EntryRow(playlist: playlist, wallpaper: wallpaper, entryID: entry.id) {
                    if !hasTimes {
                        Button("Move Up", systemImage: "arrow.up") { move(entry.id, by: -1) }
                            .keyboardShortcut(.upArrow, modifiers: .option)
                            .disabled(entry.id == contents.first?.entry.id)
                        Button("Move Down", systemImage: "arrow.down") { move(entry.id, by: 1) }
                            .keyboardShortcut(.downArrow, modifiers: .option)
                            .disabled(entry.id == contents.last?.entry.id)
                    }
                    Divider()
                    Button("Remove from Playlist", systemImage: "minus.circle") { change { playlist.remove(entry) } }
                } controls: {
                    if hasTimes { StartPicker(start: start(of: entry)) }
                    Button("Remove from Playlist", systemImage: "minus.circle") { change { playlist.remove(entry) } }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove from Playlist")
                        .accessibilityLabel("Remove “\(wallpaper.title)” from Playlist")
                }
            }
            // With times, the order follows from them.
            .onMove(perform: hasTimes ? nil : { source, destination in
                change { playlist.entries.move(fromOffsets: source, toOffset: destination) }
            })
        }
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            guard press.modifiers.contains(.option), let selection, !hasTimes else { return .ignored }
            move(selection, by: press.key == .upArrow ? -1 : 1)
            return .handled
        }
        .onDeleteCommand {
            guard let entry = playlist.entries.first(where: { $0.id == selection }) else { return }
            change { playlist.remove(entry) }
        }
        .overlay {
            if contents.isEmpty {
                ContentUnavailableView {
                    Label("No Wallpapers", systemImage: Page.library.symbol)
                } actions: {
                    Button("Add Wallpapers…", action: add)
                }
            }
        }
        .task(id: playlist.entries) {
            // Sorting right away would pull the row away while the user is still typing the time.
            guard hasTimes, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            withAnimation { change { playlist.sortByStart() } }
        }
    }

    private func move(_ id: UUID, by places: Int) {
        guard let index = playlist.entries.firstIndex(where: { $0.id == id }),
              playlist.entries.indices.contains(index + places) else { return }
        withAnimation { change { playlist.entries.swapAt(index, index + places) } }
    }

    private func start(of entry: Playlist.Entry) -> Binding<Int> {
        Binding(get: { entry.start ?? 0 }, set: { start in change { playlist.setStart(start, of: entry) } })
    }

    private func change(_ change: () -> Void) {
        change()
        library.save()
    }
}

/// The wallpapers with the mood of a playlist. They come and go by themselves.
private struct MoodEntries: View {
    let playlist: Playlist
    let mood: Mood
    @Query private var wallpapers: [Wallpaper]

    init(playlist: Playlist, mood: Mood) {
        self.playlist = playlist
        self.mood = mood
        _wallpapers = Query(filter: Wallpaper.with(mood), sort: Library.order)
    }

    var body: some View {
        List(wallpapers) { EntryRow(playlist: playlist, wallpaper: $0, entryID: $0.id) {} controls: {} }
            .overlay {
                if wallpapers.isEmpty {
                    ContentUnavailableView {
                        Label("No Wallpapers", systemImage: Page.library.symbol)
                    } description: {
                        Text("No wallpaper has the mood “\(mood.title)” yet. Choose it in the details of a wallpaper.")
                    }
                }
            }
    }
}

private struct EntryRow<Actions: View, Controls: View>: View {
    let playlist: Playlist
    let wallpaper: Wallpaper
    let entryID: UUID
    /// For the context menu.
    @ViewBuilder let actions: Actions
    @ViewBuilder let controls: Controls
    @Environment(Desktop.self) private var desktop
    @Environment(Navigation.self) private var navigation

    var body: some View {
        HStack(spacing: 14) {
            SmallThumbnail(wallpaper: wallpaper)
            VStack(alignment: .leading, spacing: 3) {
                Text(wallpaper.title).lineLimit(1)
                Text(wallpaper.summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isCurrent {
                Label("On the desktop now", systemImage: "play.display").labelStyle(.iconOnly).foregroundStyle(.tint)
                    .help("On the desktop now")
            }
            controls
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Show Details", systemImage: "info.circle") { navigation.path.append(.wallpaper(wallpaper)) }
            actions
        }
    }

    private var isCurrent: Bool {
        !desktop.displays(with: playlist.choice).isEmpty && desktop.position(of: playlist)?.entry == entryID
    }
}

/// Chooses a time of day, in minutes after midnight.
private struct StartPicker: View {
    @Binding var start: Int

    var body: some View {
        // The picker wants a date. In UTC no day has a change of the clock.
        DatePicker("Appears at", selection: Binding(
            get: { Date(timeIntervalSinceReferenceDate: Double(start) * 60) },
            set: { start = Int($0.timeIntervalSinceReferenceDate / 60) % (24 * 60) }
        ), displayedComponents: .hourAndMinute)
        .environment(\.timeZone, .gmt)
        .datePickerStyle(.stepperField)
        .labelsHidden()
        .fixedSize()
        .help("Appears at this time of day")
    }
}
