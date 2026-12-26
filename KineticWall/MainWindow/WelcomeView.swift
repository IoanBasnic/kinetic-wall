import SwiftUI

/// Greets the user at the first start and offers a tour.
struct WelcomeView: View {
    /// What the user wants to begin with.
    enum Beginning {
        case tour
        case scenes
        case videos
        case connectors
    }

    let begin: (Beginning) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var loginItem = LoginItem()

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("Welcome to \(AppInfo.name)").font(.largeTitle.bold())
            }
            VStack(alignment: .leading, spacing: 16) {
                Point(symbol: "play.display", title: "Your desktop in motion") {
                    Text("Use your own videos, scenes that come with the app, or connect other sources. Everything stays on this Mac.")
                }
                Point(symbol: "leaf", title: "Easy on your Mac") {
                    Text("The wallpaper pauses while you can’t see it, and saves power on battery.")
                }
                Point(symbol: "menubar.rectangle", title: "Always at hand") {
                    Text("Pause it or go to the next one in the menu bar, even when this window is closed.")
                }
            }
            VStack(spacing: 4) {
                Toggle("Open at login, so that your wallpaper is always there", isOn: Binding(get: { loginItem.isOn }, set: loginItem.turn))
                if let note = loginItem.problem ?? permission {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Not Now", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Show Me Around") { begin(.tour) }
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var permission: String? {
        loginItem.needsPermission ? String(localized: "Allow it in System Settings > General > Login Items.") : nil
    }
}

private struct Point<Details: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    @ViewBuilder let details: Details

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.tint)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                details.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .combine)
    }
}
