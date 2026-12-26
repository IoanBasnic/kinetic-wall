import SwiftUI

/// Leads through the window. Darkens everything except for the place that it explains.
struct TourView: View {
    let stop: TourStop
    /// Where the entry in the sidebar is. Nil for a stop without one, or while the sidebar is closed.
    let target: CGRect?
    let begin: (WelcomeView.Beginning) -> Void
    @Environment(Navigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The keyboard belongs to the tour, whatever had it before.
    @FocusState private var hasKeyboard: Bool
    @AccessibilityFocusState private var isSpoken: Bool
    @State private var cardSize = CGSize(width: Self.width, height: 260)

    private static let width = 380.0
    private static let margin = 16.0

    var body: some View {
        GeometryReader { window in
            let hole = target?.insetBy(dx: -4, dy: -3)
            Spotlight(hole: hole ?? CGRect(origin: center(of: window.size), size: .zero))
                .fill(.black.opacity(0.4), style: FillStyle(eoFill: true))
                // Nothing behind it reacts to clicks.
                .contentShape(.rect)
                .onTapGesture {}
                .accessibilityHidden(true)
            if let hole {
                RoundedRectangle(cornerRadius: Spotlight.radius)
                    .strokeBorder(.tint, lineWidth: 2)
                    .frame(width: hole.width, height: hole.height)
                    .offset(x: hole.minX, y: hole.minY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            card
                .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
                .offset(offset(beside: hole, in: window.size))
        }
        .ignoresSafeArea()
        .animation(reducesMotion ? nil : .smooth(duration: 0.35), value: stop)
        .transition(.opacity)
        .task(id: stop) {
            isSpoken = true
            // A page that is just closing takes the keyboard along a moment later. After a second, the user may
            // have moved on with the Tab key.
            for pause in [0, 100, 200, 300, 400] {
                guard (try? await Task.sleep(for: .milliseconds(pause))) != nil else { return }
                hasKeyboard = true
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 18) {
            if stop == .menuBar { MenuBarPicture() }
            GuideText(guide: stop.guide)
                .id(stop)
                .accessibilityFocused($isSpoken)
            if stop == .end {
                HStack {
                    Button("Choose a Scene") { begin(.scenes) }
                    Button("Add Videos…") { begin(.videos) }
                    Button("Connectors") { begin(.connectors) }
                }
            }
            HStack(spacing: 10) {
                if stop != .end { Button("Skip", role: .cancel, action: navigation.endTour).keyboardShortcut(.cancelAction) }
                Spacer()
                Text("\(number) of \(TourStop.all.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                if number > 1 { Button("Back") { navigation.moveTour(by: -1) } }
                Button(stop == .end ? "Done" : "Next") { navigation.moveTour(by: 1) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: Self.width)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.separator) }
        .shadow(radius: 24, y: 8)
        .focusable(interactions: .edit)
        .focused($hasKeyboard)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .escape]) { press in
            switch press.key {
            case .leftArrow: navigation.moveTour(by: -1)
            case .rightArrow: if stop != .end { navigation.moveTour(by: 1) }
            default: navigation.endTour()
            }
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var number: Int { (TourStop.all.firstIndex(of: stop) ?? 0) + 1 }

    private func center(of size: CGSize) -> CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }

    /// Beside its place in the sidebar, near the menu bar, or in the middle. Always completely inside the window.
    private func offset(beside hole: CGRect?, in window: CGSize) -> CGSize {
        let last = CGSize(width: window.width - cardSize.width - Self.margin, height: window.height - cardSize.height - Self.margin)
        let wanted = if let hole {
            CGSize(width: hole.maxX + Self.margin, height: hole.minY)
        } else if stop == .menuBar {
            CGSize(width: last.width, height: 64)
        } else {
            CGSize(width: (window.width - cardSize.width) / 2, height: (window.height - cardSize.height) / 2)
        }
        return CGSize(width: max(Self.margin, min(wanted.width, last.width)), height: max(Self.margin, min(wanted.height, last.height)))
    }
}

/// Everything except for a hole.
private nonisolated struct Spotlight: Shape {
    static let radius = 10.0
    var hole: CGRect

    /// Lets the hole glide from one place to the next.
    var animatableData: CGRect.AnimatableData {
        get { hole.animatableData }
        set { hole.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: hole, cornerSize: CGSize(width: Self.radius, height: Self.radius))
        return path
    }
}

/// The right end of the menu bar, with the app's own symbol highlighted.
private struct MenuBarPicture: View {
    var body: some View {
        HStack(spacing: 14) {
            Spacer()
            Image(systemName: MenuBarMenu.symbol)
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.tint, in: .rect(cornerRadius: 6))
            Group {
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Image(systemName: "switch.2")
                Text(Date.now, format: .dateTime.hour().minute())
            }
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(.quaternary, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
