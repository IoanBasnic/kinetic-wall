import SwiftUI

/// A place that the guided tour explains.
enum TourStop: Hashable {
    case page(Page)
    case menuBar
    case settings
    case end

    static let all: [TourStop] = Page.allCases.map(Self.page) + [.menuBar, .settings, .end]

    var page: Page? { if case .page(let page) = self { page } else { nil } }
}

/// What a place is for, and what one can do there. The tour and the info button of each page say the same.
struct Guide {
    struct Tip: Hashable {
        let symbol: String
        let text: String
    }

    let symbol: String
    let title: String
    let summary: String
    var tips: [Tip] = []
}

extension TourStop {
    var guide: Guide {
        switch self {
        case .page(let page): Guide(symbol: page.symbol, title: page.title, summary: page.summary, tips: page.tips)
        case .menuBar:
            Guide(
                symbol: "menubar.rectangle", title: String(localized: "Always at Hand"),
                summary: String(localized: "This symbol sits at the top of your screen, even when the window is closed. The wallpaper goes on without the window."),
                tips: [
                    .init(symbol: "pause", text: String(localized: "Pause the wallpaper, or show the next one.")),
                    .init(symbol: "leaf", text: String(localized: "It also pauses by itself while you can’t see it, and saves power on battery.")),
                ]
            )
        case .settings:
            Guide(
                symbol: "gearshape", title: String(localized: "Make It Yours"),
                summary: String(localized: "The settings are in the app menu, or press ⌘ and the comma key."),
                tips: [
                    .init(symbol: "power", text: String(localized: "Open at login, so that your wallpaper is always there.")),
                    .init(symbol: "battery.75percent", text: String(localized: "Choose what happens on battery power.")),
                    .init(symbol: "internaldrive", text: String(localized: "See how much space your videos take.")),
                ]
            )
        case .end:
            Guide(
                symbol: "checkmark.seal", title: String(localized: "That’s It"),
                summary: String(localized: "The info button on each page tells you all of this again, and the tour is in the Help menu. How do you want to begin?")
            )
        }
    }
}

extension Page {
    var summary: String {
        switch self {
        case .screens: String(localized: "What you see on your desktop and on the Lock Screen. Both can be the same, or different.")
        case .discover: String(localized: "Scenes that come with \(AppInfo.name). Your Mac draws them live, so they are sharp on every display.")
        case .connectors: String(localized: "Brings in videos from other places: NASA, a stock library, your own cloud storage, or any web API.")
        case .library: String(localized: "Everything you have: your own videos, your downloads, and the scenes you added.")
        case .favorites: String(localized: "The wallpapers you like best, all in one place.")
        case .playlists: String(localized: "A playlist changes the wallpaper by itself.")
        case .creator: String(localized: "Makes a wallpaper out of any video. The original stays as it is.")
        }
    }

    var tips: [Guide.Tip] {
        switch self {
        case .screens: [
            .init(symbol: "rectangle.on.rectangle", text: String(localized: "Choose a wallpaper for each of them, or use the same for both.")),
            .init(symbol: "cursorarrow.click", text: String(localized: "It also works from any wallpaper: “Set Wallpaper” asks where it should go.")),
            .init(symbol: "lock.display", text: String(localized: "For the Lock Screen, macOS asks you to allow it once. This part is still an experiment.")),
        ]
        case .discover: [
            .init(symbol: "play.display", text: String(localized: "“Set Wallpaper” puts a scene on your desktop, on the Lock Screen, or both.")),
            .init(symbol: "cursorarrow.motionlines", text: String(localized: "Move the pointer over the desktop. All scenes react to it.")),
        ]
        case .connectors: [
            .init(symbol: "arrow.down.circle", text: String(localized: "Pick a video, and it is downloaded into your library. From then on, it works without the internet.")),
            .init(symbol: "key", text: String(localized: "Keys and passwords stay in the keychain of your Mac.")),
            .init(symbol: "hand.raised", text: String(localized: "Without a connector, \(AppInfo.name) never uses the internet.")),
        ]
        case .library: [
            .init(symbol: "plus", text: String(localized: "Add videos with the plus button, or drop MP4 and MOV files into this window.")),
            .init(symbol: "cursorarrow.rays", text: String(localized: "Point at a wallpaper to see it move. Click it to see more, and to set it.")),
            .init(symbol: "contextualmenu.and.cursorarrow", text: String(localized: "A right click shows everything else that you can do with it.")),
        ]
        case .favorites: [
            .init(symbol: "heart", text: String(localized: "Click the heart on any wallpaper, and it appears here.")),
        ]
        case .playlists: [
            .init(symbol: "clock", text: String(localized: "Every few minutes, or at set times: a bright one in the morning, a dark one at night.")),
            .init(symbol: "theatermasks", text: String(localized: "A playlist for a mood fills itself with all wallpapers that have this mood.")),
            .init(symbol: "display.2", text: String(localized: "With several displays, each one can have a playlist of its own.")),
        ]
        case .creator: [
            .init(symbol: "scissors", text: String(localized: "Cut out the best part, and let the app find a smooth loop.")),
            .init(symbol: "crop", text: String(localized: "Crop it to the shape of your display, slow it down, or make it smaller.")),
            .init(symbol: "photo.badge.plus", text: String(localized: "The result is a new wallpaper in your library.")),
        ]
        }
    }
}

/// The words of a guide, for the tour and the info button.
struct GuideText: View {
    let guide: Guide

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(guide.title, systemImage: guide.symbol)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(guide.summary)
            ForEach(guide.tips, id: \.self) { tip in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: tip.symbol).foregroundStyle(.tint).frame(width: 22).accessibilityHidden(true)
                    Text(tip.text).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Explains a page to those who ask.
struct InfoButton: View {
    let page: Page
    @Environment(Navigation.self) private var navigation
    @State private var isOpen = false

    var body: some View {
        Button("About This Page", systemImage: "info.circle") { isOpen.toggle() }
            .help("What is this page for?")
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 16) {
                    GuideText(guide: TourStop.page(page).guide)
                    Button("Take the Tour") {
                        isOpen = false
                        navigation.startTour()
                    }
                    .buttonStyle(.link)
                }
                .padding(20)
                .frame(width: 340)
            }
    }
}
