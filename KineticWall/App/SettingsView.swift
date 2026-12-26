import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @State private var showsAcknowledgements = false

    var body: some View {
        Form {
            LoginItemSection()
            BatterySection()
            MotionSection()
            LockScreenSection()
            StorageSection()
            Section {
                Button("Acknowledgements…") { showsAcknowledgements = true }.buttonStyle(.link)
            }
        }
        .sheet(isPresented: $showsAcknowledgements) { AcknowledgementsView() }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}

private struct LoginItemSection: View {
    @State private var loginItem = LoginItem()

    var body: some View {
        Section {
            Toggle("Open at login", isOn: Binding(get: { loginItem.isOn }, set: loginItem.turn))
            if loginItem.needsPermission {
                LabeledContent("macOS needs your permission first.") {
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
        } footer: {
            if let problem = loginItem.problem {
                Text(problem).foregroundStyle(.red)
            } else {
                Text("Only the wallpaper appears then, without this app’s window.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}

private struct BatterySection: View {
    @Environment(WallpaperEngine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        Section {
            Picker("On battery power", selection: $engine.batteryBehavior) {
                ForEach(BatteryBehavior.allCases, id: \.self) { behavior in
                    Text(behavior.title).tag(behavior)
                }
            }
        } footer: {
            Text("""
                Reduced quality shows fewer frames per second. It also applies in Low Power Mode and when the \
                Mac gets hot. The wallpaper always pauses while you can’t see it.
                """)
        }
    }
}

/// Only there while “Reduce motion” is on. For everyone else it would be a riddle.
private struct MotionSection: View {
    @Environment(WallpaperEngine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        if engine.reducesMotion {
            Section {
                Toggle("Move wallpapers anyway", isOn: $engine.playsDespiteReducedMotion)
            } footer: {
                Text("“Reduce motion” is on in the accessibility settings of your Mac, so wallpapers stand still.")
            }
        }
    }
}

private struct StorageSection: View {
    @Environment(Library.self) private var library
    @State private var use: Library.StorageUse?

    var body: some View {
        Section {
            LabeledContent("Videos") {
                size(use?.videos)
                Button("Show in Finder") { NSWorkspace.shared.open(library.videosFolder) }
            }
            LabeledContent("Cache") {
                size(use?.cache)
                Button("Clear") {
                    library.clearCache()
                    Task { use = await library.storageUse() }
                }
                .disabled(use?.cache == 0)
            }
        } header: {
            Text("Storage")
        } footer: {
            Text("The cache holds small pictures of your videos. They are made again when needed.")
        }
        // Counts again when videos are added or deleted while the window is open.
        .task(id: library.count) { use = await library.storageUse() }
    }

    @ViewBuilder private func size(_ bytes: Int?) -> some View {
        if let bytes {
            Text(Int64(bytes), format: .byteCount(style: .file))
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

extension BatteryBehavior {
    var title: LocalizedStringKey {
        switch self {
        case .keepPlaying: "Keep playing"
        case .reduceQuality: "Reduce quality"
        case .pause: "Pause"
        }
    }
}

extension PlaybackLimit {
    /// Tells the user why the wallpaper doesn't play normally.
    var explanation: LocalizedStringKey {
        switch (reason, playback) {
        case (.reducedMotion, _): "Still, because “Reduce motion” is on"
        case (.battery, .paused): "Paused to save battery"
        case (.battery, _): "Reduced quality to save battery"
        case (.lowPowerMode, _): "Reduced quality in Low Power Mode"
        case (.heat, .paused): "Paused until the Mac cools down"
        case (.heat, _): "Reduced quality while the Mac is hot"
        }
    }
}
