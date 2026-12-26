import SwiftData
import SwiftUI

/// What there is in one connector, with search. More is loaded while the user scrolls.
struct ConnectionPage: View {
    let id: UUID
    @Environment(Connections.self) private var connections

    var body: some View {
        // It can be removed while it is open.
        if let connection = connections[id] {
            ResultsGrid(browser: connections.browser(for: connection))
                // A changed connection begins from the start.
                .id(connection)
        }
    }
}

private struct ResultsGrid: View {
    @Bindable var browser: Browser
    @Environment(Navigation.self) private var navigation
    @Query(filter: Wallpaper.downloaded) private var downloaded: [Wallpaper]
    @State private var isEditing = false
    private static let layout = GridLayout(minimum: 220, maximum: 320, spacing: 20, lineSpacing: 22)

    var body: some View {
        let owned = Dictionary(downloaded.compactMap { wallpaper in wallpaper.source.map { ($0, wallpaper) } }) { first, _ in first }
        SelectableGrid(wallpapers: browser.wallpapers, layout: Self.layout) { before, visible in
            browser.pictures.prepare(WallpaperGrid.upcoming(in: browser.wallpapers, before: before, visible: visible))
            // Two rows before the end, so that nobody has to wait.
            if visible.upperBound > browser.wallpapers.count - 8 { browser.loadMore() }
        } open: { wallpaper in
            navigation.path.append(.remote(wallpaper, browser.connection.id))
        } tile: { wallpaper, isSelected, open in
            RemoteTile(
                wallpaper: wallpaper, connection: browser.connection, pictures: browser.pictures, owned: owned[wallpaper.source.absoluteString],
                isSelected: isSelected, open: open
            )
        }
        .onKeyPress(.escape) {
            navigation.goBack()
            return .handled
        }
        .safeAreaBar(edge: .top) {
            if let website = browser.connection.service.kind.website, !browser.wallpapers.isEmpty {
                Link("Videos from \(browser.connection.service.kind.title)", destination: website)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, GridLayout.margin)
                    .padding(.vertical, 6)
            }
        }
        .safeAreaInset(edge: .bottom) { nextPage }
        .overlay { if browser.wallpapers.isEmpty { emptyPage } }
        .searchable(text: $browser.text, prompt: "Search \(browser.connection.name)")
        .onSubmit(of: .search) { browser.search() }
        .navigationTitle(browser.connection.name)
        .navigationSubtitle(browser.hasMore ? "More than \(browser.wallpapers.count) videos" : "\(browser.wallpapers.count) videos")
        .toolbar {
            Button("Load Again", systemImage: "arrow.clockwise") { browser.search() }
                .help("Load Again")
            if browser.connection.service.kind != .nasa {
                Button("Edit Connector…", systemImage: "slider.horizontal.3") { isEditing = true }
                    .help("Edit Connector…")
            }
        }
        .sheet(isPresented: $isEditing) { ConnectionForm(subject: .existing(browser.connection)) }
        .onAppear(perform: browser.begin)
    }

    /// Only there while the next page is on its way, or when it can't be loaded.
    @ViewBuilder private var nextPage: some View {
        if !browser.wallpapers.isEmpty, browser.isLoading || browser.problem != nil {
            HStack(spacing: 10) {
                if let problem = browser.problem {
                    Text(problem)
                    Button("Try Again", action: browser.retry)
                } else {
                    ProgressView().controlSize(.small)
                    Text("Loading more…")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .glassEffect()
            .padding(.bottom, 12)
        }
    }

    @ViewBuilder private var emptyPage: some View {
        if browser.isLoading {
            ProgressView("Looking around…")
        } else if let problem = browser.problem {
            ContentUnavailableView {
                Label("Nothing Can Be Loaded", systemImage: "wifi.exclamationmark")
            } description: {
                Text(problem)
            } actions: {
                Button("Try Again", action: browser.retry)
                if browser.connection.service.kind != .nasa { Button("Edit Connector…") { isEditing = true } }
            }
        } else if browser.hasMore {
            // A bucket can begin with thousands of other files.
            ContentUnavailableView {
                Label("Nothing So Far", systemImage: "film.stack")
            } description: {
                Text(browser.text.isEmpty ? "The first files here aren’t videos." : "The first files here don’t match “\(browser.text)”.")
            } actions: {
                Button("Look Further", action: browser.loadMore)
            }
        } else if browser.hasBegun {
            if browser.text.isEmpty {
                ContentUnavailableView(
                    "No Videos", systemImage: "film.stack", description: Text("There are no MP4 or MOV videos here.")
                )
            } else {
                ContentUnavailableView.search(text: browser.text)
            }
        }
    }
}

/// One result. Light like `WallpaperTile`, and for the same reason.
private struct RemoteTile: View {
    let wallpaper: RemoteWallpaper
    let connection: Connection
    let pictures: RemotePictures
    /// Set if it is in the library already.
    let owned: Wallpaper?
    let isSelected: Bool
    let open: () -> Void
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen
    @Environment(Downloads.self) private var downloads
    @State private var isHovering = false

    var body: some View {
        let download = downloads[wallpaper], summary = wallpaper.summary
        VStack(alignment: .leading, spacing: 0) {
            RemotePicture(wallpaper: wallpaper, pictures: pictures)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if owned != nil || download != nil || isHovering || isSelected {
                        TileState(isOwned: owned != nil, download: download, start: add).padding(8)
                    }
                }
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    if isSelected { RoundedRectangle(cornerRadius: 13).strokeBorder(.tint, lineWidth: 3).padding(-4) }
                }
            Text(wallpaper.title)
                .lineLimit(1)
                .padding(.top, 7)
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 1)
        }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .onHover { isHovering = $0 }
        // For VoiceOver a tile is one button.
        .accessibilityElement()
        .accessibilityLabel("\(wallpaper.title), \(summary)")
        .accessibilityValue(owned != nil ? Text("In your library") : download != nil ? Text("On its way") : Text(verbatim: ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityActions {
            UseItems(apply: set)
            if owned == nil { Button("Add to Library", action: add) }
        }
        .contextMenu {
            UseItems(apply: set)
            if owned == nil {
                Divider()
                Button("Add to Library", systemImage: "arrow.down.circle", action: add)
            }
            if let page = wallpaper.page {
                Divider()
                Link(destination: page) { Label("Show on Website", systemImage: "safari") }
            }
        }
    }

    private func add() { downloads.start(wallpaper, from: connection) }
    /// As soon as it has arrived.
    private func set(_ use: WallpaperUse) {
        downloads.start(wallpaper, from: connection) { [desktop, lockScreen] in desktop.use($0, for: use, lockScreen) }
    }
}

/// The corner of a tile: in the library, on its way, or a button to get it.
private struct TileState: View {
    let isOwned: Bool
    let download: Download?
    let start: () -> Void

    var body: some View {
        if isOwned {
            Image(systemName: "checkmark").tileBadge().help("In your library")
        } else if let download, download.problem == nil {
            ProgressView(value: download.progress ?? 0)
                .progressViewStyle(.circular)
                .controlSize(.small)
                .tint(.white)
                .padding(5)
                .background(.black.opacity(0.55), in: .circle)
        } else {
            Button(action: start) { Image(systemName: download == nil ? "arrow.down" : "arrow.clockwise").tileBadge() }
                .buttonStyle(.plain)
                .help(download?.problem ?? String(localized: "Add to Library"))
        }
    }
}

extension View {
    /// White on dark, so that it is readable on any picture.
    fileprivate func tileBadge() -> some View {
        font(.caption.bold()).foregroundStyle(.white).frame(width: 14, height: 14).padding(6).background(.black.opacity(0.55), in: .circle)
    }
}

/// The small picture of a result. Fills the space it gets, so it has to be clipped.
struct RemotePicture: View {
    private let wallpaper: RemoteWallpaper
    private let pictures: RemotePictures
    @State private var image: CGImage?
    @State private var isMissing = false

    init(wallpaper: RemoteWallpaper, pictures: RemotePictures) {
        self.wallpaper = wallpaper
        self.pictures = pictures
        _image = State(initialValue: pictures.imageInMemory(of: wallpaper))
    }

    var body: some View {
        // A plain color, because the blurred ones cost time while scrolling.
        Color.gray.opacity(0.2)
            .overlay {
                if let image = image ?? pictures.imageInMemory(of: wallpaper) {
                    Image(decorative: image, scale: 2).resizable().scaledToFill()
                } else if isMissing {
                    Image(systemName: "film").font(.largeTitle).foregroundStyle(.tertiary)
                }
            }
            .task {
                guard image == nil else { return }
                image = await pictures.image(of: wallpaper)
                isMissing = image == nil && !Task.isCancelled
            }
            .onDisappear { image = nil }
    }
}
