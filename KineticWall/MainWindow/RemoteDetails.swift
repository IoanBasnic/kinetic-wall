import SwiftData
import SwiftUI

/// A large preview of a wallpaper that is not on this Mac yet, and the versions to choose from.
struct RemoteDetails: View {
    let wallpaper: RemoteWallpaper
    let connectionID: UUID
    @Environment(Connections.self) private var connections
    @Environment(Downloads.self) private var downloads
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen
    @Environment(Navigation.self) private var navigation
    @Query private var owned: [Wallpaper]
    @State private var preview: URL?
    @State private var files: [RemoteFile] = []
    @State private var version = ""
    @State private var problem: String?
    @FocusState private var isPictureFocused: Bool

    init(wallpaper: RemoteWallpaper, connectionID: UUID) {
        self.wallpaper = wallpaper
        self.connectionID = connectionID
        let source = wallpaper.source.absoluteString
        _owned = Query(filter: #Predicate { $0.source == source })
    }

    var body: some View {
        if let connection = connections[connectionID] {
            VStack(spacing: 0) {
                picture(connection)
                    .aspectRatio(desktop.engine.displays.first?.shape ?? 16 / 9, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .focusable(interactions: .edit)
                    .focused($isPictureFocused)
                    .focusEffectDisabled()
                    .onKeyPress(.escape) {
                        navigation.goBack()
                        return .handled
                    }
                    .padding([.horizontal, .top], 20)
                    .frame(minHeight: 160)
                Form {
                    if let download = downloads[wallpaper] {
                        Section { DownloadRow(download: download) }
                    } else if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                    }
                    Section {
                        LabeledContent("Title", value: wallpaper.title)
                        if !wallpaper.creator.isEmpty { LabeledContent("Creator", value: wallpaper.creator) }
                        if wallpaper.width > 0 { LabeledContent("Resolution", value: "\(wallpaper.width) × \(wallpaper.height)") }
                        if wallpaper.duration > 0 { LabeledContent("Duration", value: timeText(wallpaper.duration)) }
                        LabeledContent("From") {
                            if let page = wallpaper.page { Link(connection.name, destination: page) } else { Text(connection.name) }
                        }
                        if owned.isEmpty, downloads[wallpaper] == nil { versions }
                    }
                    if !wallpaper.about.isEmpty {
                        Section { Text(wallpaper.about).foregroundStyle(.secondary).textSelection(.enabled) }
                    }
                }
                .formStyle(.grouped)
                .frame(minHeight: 180)
            }
            .navigationTitle(wallpaper.title)
            .toolbar { actions(connection) }
            .defaultFocus($isPictureFocused, true)
            .task { await look(into: connection) }
        }
    }

    /// As soon as it is in the library, it doesn't need the internet any more.
    @ViewBuilder private func picture(_ connection: Connection) -> some View {
        if let wallpaper = owned.first {
            WallpaperThumbnail(wallpaper: wallpaper, library: desktop.library)
                .overlay { WallpaperPreview(file: desktop.library.file(of: wallpaper)) }
        } else {
            RemotePicture(wallpaper: wallpaper, pictures: connections.browser(for: connection).pictures)
                .overlay { if let preview { RemotePreview(url: preview) } }
        }
    }

    @ViewBuilder private var versions: some View {
        if files.count > 1 {
            Picker("Version", selection: $version) {
                ForEach(files, id: \.name) { file in Text(Self.title(of: file)).tag(file.name) }
            }
        } else if let size = files.first?.size ?? wallpaper.size {
            LabeledContent("Size") { Text(size, format: .byteCount(style: .file)) }
        }
    }

    /// For example "Large, 50 MB". Doesn't use `self`, see `TraitPicker`.
    private static func title(of file: RemoteFile) -> String {
        [file.name, file.size?.formatted(.byteCount(style: .file))].compactMap(\.self).joined(separator: ", ")
    }

    @ViewBuilder private func actions(_ connection: Connection) -> some View {
        if let wallpaper = owned.first {
            Button("Show in Library") { navigation.show(wallpaper) }
            SetWallpaperMenu { WallpaperUseItems(wallpaper: wallpaper) }
        } else {
            Button("Add to Library") { start(connection) }
                .disabled(isOnItsWay)
            SetWallpaperMenu {
                UseItems { use in start(connection) { [desktop, lockScreen] in desktop.use($0, for: use, lockScreen) } }
            }
            .disabled(isOnItsWay)
        }
    }

    private var isOnItsWay: Bool { downloads[wallpaper].map { $0.problem == nil } ?? false }

    private func start(_ connection: Connection, then: @escaping (Wallpaper) -> Void = { _ in }) {
        downloads.start(wallpaper, version: version.isEmpty ? nil : version, from: connection, then: then)
    }

    private func look(into connection: Connection) async {
        do {
            let connector = try await connections.connector(for: connection)
            async let preview = try? connector.preview(of: wallpaper)
            async let files = connector.files(of: wallpaper)
            self.preview = await preview
            self.files = try await files
            version = RemoteFile.suggestion(among: self.files)?.name ?? ""
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}

/// How far a download is, or why it failed.
struct DownloadRow: View {
    let download: Download
    @Environment(Downloads.self) private var downloads

    var body: some View {
        HStack(spacing: 14) {
            if let problem = download.problem {
                Label {
                    // Without a limit, macOS would make the window as high as the text is in the narrowest column.
                    Text("“\(download.wallpaper.title)” can’t be downloaded. \(problem)").lineLimit(3)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Try Again") { downloads.retry(download) }
                Button("Dismiss") { downloads.cancel(download) }
            } else {
                ProgressView(value: download.progress) {
                    Text("Downloading “\(download.wallpaper.title)”…").lineLimit(1)
                } currentValueLabel: {
                    Text(download.state.text).monospacedDigit()
                }
                Button("Cancel") { downloads.cancel(download) }
            }
        }
    }
}

/// All downloads, for the bar at the bottom of the window.
struct DownloadBar: View {
    @Environment(Downloads.self) private var downloads
    private static let most = 3

    var body: some View {
        VStack(spacing: 10) {
            ForEach(downloads.all.prefix(Self.most)) { DownloadRow(download: $0) }
            if downloads.all.count > Self.most {
                Text("And \(downloads.all.count - Self.most) more").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

extension Download.State {
    /// For example "12 MB of 50 MB".
    fileprivate var text: String {
        switch self {
        case .waiting: String(localized: "Waiting")
        case .loading(0, nil): String(localized: "Connecting")
        case .loading(let done, let total?): String(localized: "\(done.formatted(.byteCount(style: .file))) of \(total.formatted(.byteCount(style: .file)))")
        case .loading(let done, nil): done.formatted(.byteCount(style: .file))
        case .adding: String(localized: "Adding it to your library")
        case .failed(let problem): problem
        }
    }
}
