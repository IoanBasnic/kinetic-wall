import SwiftUI

/// Puts a wallpaper or playlist on the desktop. With several displays, a menu offers each of them.
struct DesktopButton: View {
    let item: DesktopChoice
    let title: LocalizedStringKey
    /// Shown instead when it is on all displays.
    let currentTitle: LocalizedStringKey
    @Environment(Desktop.self) private var desktop

    var body: some View {
        let displays = desktop.engine.displays
        let isEverywhere = desktop.displays(with: item).count == displays.count
        if displays.count > 1 {
            Menu(title) {
                DisplayItems(item: item)
            } primaryAction: {
                desktop.set(item)
            }
        } else {
            Button(isEverywhere ? currentTitle : title) { desktop.set(item) }
                .disabled(isEverywhere)
        }
    }
}

/// The same for context menus.
struct DesktopItems: View {
    let item: DesktopChoice
    let title: LocalizedStringKey
    @Environment(Desktop.self) private var desktop

    var body: some View {
        if desktop.engine.displays.count > 1 {
            Menu(title, systemImage: "play.display") { DisplayItems(item: item) }
        } else {
            Button(title, systemImage: "play.display") { desktop.set(item) }
        }
    }
}

/// All displays together and each one on its own. A checkmark shows where it is now.
struct DisplayItems: View {
    let item: DesktopChoice
    /// Called before the desktop changes.
    var willChange: () -> Void = {}
    @Environment(Desktop.self) private var desktop

    var body: some View {
        let current = desktop.displays(with: item)
        Button("On All Displays") {
            willChange()
            desktop.set(item)
        }
        Divider()
        ForEach(desktop.engine.displays) { display in
            Toggle(display.name, isOn: Binding(
                get: { current.contains(display) },
                set: { _ in
                    willChange()
                    desktop.set(item, on: display)
                }
            ))
        }
    }
}
