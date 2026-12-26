import AppKit
import SwiftUI

/// The part of the settings for the Lock Screen.
struct LockScreenSection: View {
    @Environment(LockScreen.self) private var lockScreen
    @State private var asksForRestart = false

    var body: some View {
        Section {
            Toggle("Show my wallpaper on the Lock Screen", isOn: Binding(get: { lockScreen.isOn }, set: lockScreen.turn))
                // After an update of macOS it may not work any more. Turning it off still has to.
                .disabled(lockScreen.obstacle != nil && !lockScreen.isOn)
            if lockScreen.needsHand {
                step("Choose the wallpaper you had before. \(AppInfo.name) can’t bring back Apple’s moving wallpapers.")
            } else {
                switch lockScreen.status {
                case .off: EmptyView()
                case .waitingForChoice:
                    step("One step is left: choose “Current Wallpaper” under “\(AppInfo.name)”.")
                    restart("Is “\(AppInfo.name)” missing there?")
                case .active:
                    LabeledContent("Your wallpaper is on the Lock Screen.") {
                        Button("Restore Original", action: lockScreen.restoreOriginal)
                    }
                    restart("Is the Lock Screen grey or outdated?")
                }
            }
        } header: {
            Text("Lock Screen (Experimental)")
        } footer: {
            if let problem = lockScreen.obstacle ?? lockScreen.problem {
                Text(problem).foregroundStyle(.red)
            } else {
                Text("""
                    You choose its wallpaper under “\(Page.screens.title)”. The video plays while the Mac is locked, and scenes \
                    appear as a still picture. macOS has no official way to do this, so an update of macOS can break it.
                    """)
            }
        }
        // The user may have chosen something in System Settings in the meantime.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lockScreen.refresh()
        }
        .onAppear(perform: lockScreen.refresh)
        .confirmationDialog("Restart the wallpaper service of macOS?", isPresented: $asksForRestart) {
            Button("Restart", action: lockScreen.restartService)
        } message: {
            Text("macOS can lose track of \(AppInfo.name) after it was updated or moved. The service starts again by itself.")
        }
    }

    private func restart(_ question: LocalizedStringKey) -> some View {
        LabeledContent(question) { Button("Restart Wallpaper Service…") { asksForRestart = true } }
    }

    private func step(_ text: LocalizedStringKey) -> some View {
        LabeledContent(text) { Button("Open Wallpaper Settings…", action: lockScreen.openSystemSettings) }
    }
}
