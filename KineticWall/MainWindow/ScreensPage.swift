import SwiftData
import SwiftUI

/// What is on the desktop and on the Lock Screen, side by side. Both can be changed here, together or on their own.
struct ScreensPage: View {
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen
    @State private var request: Request?

    /// What the user is choosing a wallpaper for.
    private enum Request: Hashable, Identifiable {
        case desktop(DisplayID)
        case lockScreen

        var id: Self { self }
    }

    var body: some View {
        let displays = desktop.engine.displays
        ScrollView {
            VStack(spacing: 28) {
                if displays.count > 1 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 420), spacing: 26, alignment: .top)], spacing: 28) { cards(displays) }
                } else {
                    HStack(alignment: .top, spacing: 26) { cards(displays) }
                }
                if lockScreen.status != .off { sameForBoth }
            }
            .padding(GridLayout.margin)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(Page.screens.title)
        .sheet(item: $request) { request in
            switch request {
            case .desktop(let id):
                WallpaperPicker(title: String(localized: "Wallpaper for the Desktop"), current: display(id).flatMap(desktop.wallpaper(on:))) { wallpaper in
                    // Whether the Lock Screen changes as well is up to the switch on this page.
                    if displays.count > 1, let display = display(id) { desktop.set(wallpaper.choice, on: display) } else { desktop.set(wallpaper.choice) }
                }
            case .lockScreen:
                WallpaperPicker(
                    title: String(localized: "Wallpaper for the Lock Screen"), current: displays.first.flatMap(desktop.lockScreenWallpaper(on:)),
                    choose: desktop.setLockScreen
                )
            }
        }
        .onAppear(perform: lockScreen.refresh)
    }

    @ViewBuilder private func cards(_ displays: [Display]) -> some View {
        ForEach(displays) { display in
            DesktopCard(display: display, isOnly: displays.count == 1) { request = .desktop(display.id) }
        }
        if let display = displays.first { LockScreenCard(display: display) { request = .lockScreen } }
    }

    private var sameForBoth: some View {
        VStack(spacing: 6) {
            Toggle("Use the same wallpaper for both", isOn: Binding(get: { desktop.lockScreenWallpaper == nil }, set: setSame))
                .toggleStyle(.switch)
            Text(desktop.lockScreenWallpaper == nil
                ? "When the desktop changes, the Lock Screen changes with it, also with playlists."
                : "The Lock Screen keeps its own wallpaper when the desktop changes.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func setSame(_ isSame: Bool) {
        if isSame { return desktop.setLockScreen(nil) }
        // At first, nothing looks different. From here on, each can be changed alone.
        desktop.keepLockScreen()
        if desktop.lockScreenWallpaper == nil { request = .lockScreen }
    }

    private func display(_ id: DisplayID) -> Display? { desktop.engine.displays.first { $0.id == id } }
}

private struct DesktopCard: View {
    let display: Display
    let isOnly: Bool
    let pick: () -> Void
    @Environment(Desktop.self) private var desktop
    @Query(sort: \Playlist.position) private var playlists: [Playlist]

    var body: some View {
        let wallpaper = desktop.wallpaper(on: display)
        ScreenCard(
            title: isOnly ? String(localized: "Desktop") : display.name, symbol: WallpaperUse.desktop.symbol, details: details(wallpaper),
            wallpaper: wallpaper, shape: display.shape, pick: pick
        ) {
            EmptyView()
        } controls: {
            if playlists.isEmpty {
                Button("Change…", action: pick)
            } else {
                Menu("Change") {
                    Button("Wallpaper…", action: pick)
                    Section("Playlists") {
                        ForEach(playlists) { playlist in Button(playlist.name) { set(playlist.choice) } }
                    }
                }
                .fixedSize()
            }
        }
    }

    private func details(_ wallpaper: Wallpaper?) -> String {
        guard let wallpaper else { return String(localized: "Nothing chosen yet") }
        guard let playlist = desktop.playlist(on: display) else { return wallpaper.title }
        return String(localized: "\(wallpaper.title), from the playlist “\(playlist.name)”")
    }

    private func set(_ choice: DesktopChoice) {
        if isOnly { desktop.set(choice) } else { desktop.set(choice, on: display) }
    }
}

private struct LockScreenCard: View {
    let display: Display
    let pick: () -> Void
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen

    var body: some View {
        let wallpaper = desktop.lockScreenWallpaper(on: display), isActive = lockScreen.status == .active
        ScreenCard(
            title: String(localized: "Lock Screen"), symbol: WallpaperUse.lockScreen.symbol, details: details(wallpaper), wallpaper: wallpaper,
            shape: display.shape, pick: isActive ? pick : lockScreen.begin
        ) {
            LockScreenClock().opacity(isActive ? 1 : 0.4)
            if !isActive { Color.black.opacity(0.45) }
        } controls: {
            switch lockScreen.status {
            case .active:
                HStack {
                    Button("Change…", action: pick)
                    Menu("More", systemImage: "ellipsis") {
                        Button("Restart Wallpaper Service", systemImage: "arrow.clockwise", action: lockScreen.restartService)
                        Button("Turn Off", systemImage: "xmark") { lockScreen.turn(on: false) }
                    }
                    .labelStyle(.iconOnly)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("If the Lock Screen is grey or outdated, restart the wallpaper service of macOS.")
                }
            case .waitingForChoice: Button("Finish Setup…", action: lockScreen.begin).buttonStyle(.borderedProminent)
            case .off: Button("Set Up…", action: lockScreen.begin).buttonStyle(.borderedProminent)
            }
        }
    }

    private func details(_ wallpaper: Wallpaper?) -> String {
        switch lockScreen.status {
        case .off: String(localized: "Your wallpaper can appear here too. macOS asks you to allow it once.")
        case .waitingForChoice: String(localized: "One step is left in System Settings.")
        case .active: wallpaper?.title ?? String(localized: "Nothing chosen yet")
        }
    }
}

/// A screen in small, what is on it, and what can be done with it.
private struct ScreenCard<Overlay: View, Controls: View>: View {
    let title: String
    let symbol: String
    let details: String
    let wallpaper: Wallpaper?
    let shape: Double
    /// Clicking the picture does the same as the main button.
    let pick: () -> Void
    @ViewBuilder let overlay: Overlay
    @ViewBuilder let controls: Controls
    @Environment(Library.self) private var library

    var body: some View {
        VStack(spacing: 14) {
            LinearGradient(colors: [.indigo, .blue], startPoint: .top, endPoint: .bottom)
                .overlay {
                    if let wallpaper {
                        WallpaperThumbnail(wallpaper: wallpaper, library: library)
                            .overlay { WallpaperPreview(file: library.file(of: wallpaper)) }
                            .id(wallpaper.id)
                    }
                }
                .overlay { overlay }
                .aspectRatio(shape, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator, lineWidth: 2) }
                .contentShape(.rect)
                .onTapGesture(perform: pick)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Label(title, systemImage: symbol).font(.title3.bold())
                Text(details)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    // The same height for both cards, so that their buttons are side by side.
                    .lineLimit(2, reservesSpace: true)
            }
            controls
        }
        .frame(maxWidth: 520)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// The date and the time, roughly where macOS shows them. It tells the two screens apart at first sight.
struct LockScreenClock: View {
    var body: some View {
        TimelineView(.everyMinute) { now in
            VStack(spacing: 0) {
                Text(now.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.caption.weight(.semibold))
                Text(now.date, format: .dateTime.hour().minute()).font(.system(size: 40, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 5)
            .padding(.top, 16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }
}
