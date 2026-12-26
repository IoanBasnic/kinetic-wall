import SwiftUI

/// Leads through the one step on the way to the Lock Screen that macOS leaves to the user. Notices by itself when it is
/// done.
struct LockScreenGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LockScreen.self) private var lockScreen

    var body: some View {
        VStack(spacing: 20) {
            if let obstacle = lockScreen.obstacle {
                headline("The Lock Screen Isn’t Available", symbol: "exclamationmark.triangle", color: .yellow, text: obstacle)
                close("OK")
            } else if lockScreen.status == .active {
                headline(
                    "Your Lock Screen Is Ready", symbol: "checkmark.circle.fill", color: .green,
                    text: String(localized: "From now on, \(AppInfo.name) changes it by itself. You can choose its wallpaper any time under “\(Page.screens.title)”.")
                )
                close("Done")
            } else {
                steps
            }
        }
        .padding(28)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        // In case that macOS didn't report the change.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in lockScreen.refresh() }
    }

    @ViewBuilder private var steps: some View {
        headline(
            "One Step in System Settings", symbol: WallpaperUse.lockScreen.symbol, color: .accentColor,
            text: String(localized: "Only you can allow an app on the Lock Screen. You do this once.")
        )
        VStack(alignment: .leading, spacing: 14) {
            step(1, "Open the wallpaper settings of your Mac with the button below.")
            step(2, "Scroll to “\(AppInfo.name)” and click the picture “Current Wallpaper”.")
            TilePicture().padding(.leading, 40)
            step(3, "Come back here. \(AppInfo.name) notices it by itself.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Waiting for your choice…").foregroundStyle(.secondary)
        }
        DisclosureGroup("“\(AppInfo.name)” isn’t there?") {
            VStack(alignment: .leading, spacing: 10) {
                Text("After installing or moving the app, macOS can take a minute to find it. Restarting its wallpaper service helps. That takes a second, and your windows stay as they are.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Restart Wallpaper Service", action: lockScreen.restartService)
                if let problem = lockScreen.problem { Text(problem).foregroundStyle(.red) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }
        HStack {
            Button("Not Now", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            Button("Open Wallpaper Settings…", action: lockScreen.openSystemSettings).keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
    }

    private func headline(_ title: LocalizedStringKey, symbol: String, color: Color, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(color).accessibilityHidden(true)
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "\(number).circle.fill").font(.title2).foregroundStyle(.tint).frame(width: 28)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func close(_ title: LocalizedStringKey) -> some View {
        Button(title) { dismiss() }.keyboardShortcut(.defaultAction).controlSize(.large)
    }
}

/// What to look for in System Settings.
private struct TilePicture: View {
    @Environment(Desktop.self) private var desktop

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(AppInfo.name).font(.headline)
            HStack(alignment: .bottom, spacing: 10) {
                VStack(spacing: 5) {
                    LinearGradient(colors: [.indigo, .blue], startPoint: .top, endPoint: .bottom)
                        .overlay {
                            if let wallpaper = desktop.engine.displays.first.flatMap(desktop.lockScreenWallpaper(on:)) {
                                WallpaperThumbnail(wallpaper: wallpaper, library: desktop.library)
                            }
                        }
                        .frame(width: 112, height: 70)
                        .clipShape(.rect(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3) }
                    Text("Current Wallpaper").font(.caption)
                }
                Image(systemName: "cursorarrow.click").font(.title).foregroundStyle(.tint)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .accessibilityHidden(true)
    }
}
