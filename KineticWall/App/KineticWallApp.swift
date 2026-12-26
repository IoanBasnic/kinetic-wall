import SwiftData
import SwiftUI

@main
struct KineticWallApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        let _ = delegate.openMainWindow = { openWindow(id: MainWindow.id) }

        Window(AppInfo.name, id: MainWindow.id) {
            switch delegate.desktop {
            case .success(let desktop):
                MainWindow()
                    .environment(delegate.navigation)
                    .environment(delegate.connections)
                    .environment(delegate.downloads)
                    .environment(delegate.lockScreen)
                    .desktop(desktop)
            case .failure(let error):
                LibraryProblem(error: error)
            }
        }
        .defaultSize(width: 1100, height: 720)
        // `AppDelegate` opens it, unless the app was started at login.
        .defaultLaunchBehavior(.suppressed)
        .commands {
            SidebarCommands()
            CommandGroup(after: .sidebar) {
                PageCommands(navigation: delegate.navigation) { openWindow(id: MainWindow.id) }
            }
            CommandGroup(replacing: .newItem) {
                Button("Add Videos…") {
                    openWindow(id: MainWindow.id)
                    delegate.navigation.isChoosingVideos = true
                }
                .keyboardShortcut("o")
                .disabled((try? delegate.desktop.get()) == nil)
            }
            CommandGroup(replacing: .help) {
                Group {
                    Button("Take the Tour") {
                        openWindow(id: MainWindow.id)
                        delegate.navigation.startTour()
                    }
                    Button("Welcome to \(AppInfo.name)") {
                        openWindow(id: MainWindow.id)
                        delegate.navigation.welcome()
                    }
                }
                .disabled((try? delegate.desktop.get()) == nil)
            }
            CommandMenu("Wallpaper") {
                if case .success(let desktop) = delegate.desktop {
                    PauseButton().keyboardShortcut("p").desktop(desktop)
                    NextButton().keyboardShortcut("n", modifiers: [.command, .shift]).desktop(desktop)
                    Divider()
                    SelectionCommands().environment(delegate.navigation).environment(delegate.lockScreen).desktop(desktop)
                }
            }
        }

        MenuBarExtra(AppInfo.name, systemImage: MenuBarMenu.symbol) {
            if case .success(let desktop) = delegate.desktop {
                PlaybackMenu().desktop(desktop)
                Divider()
            }
            AppMenu()
        }

        Settings {
            if case .success(let desktop) = delegate.desktop {
                SettingsView().desktop(desktop).environment(delegate.lockScreen)
            } else {
                Text("Settings are available as soon as the library can be opened.").padding(40)
            }
        }
    }
}

extension View {
    /// Gives the views inside access to the library, the engine and the chosen wallpapers.
    func desktop(_ desktop: Desktop) -> some View {
        environment(desktop)
            .environment(desktop.engine)
            .environment(desktop.library)
            .modelContainer(desktop.library.container)
    }
}

/// Stands in for the main window if the library can't be opened.
private struct LibraryProblem: View {
    let error: any Error

    var body: some View {
        ContentUnavailableView {
            Label("Your Library Can’t Be Opened", systemImage: "exclamationmark.triangle")
        } description: {
            Text("""
                Its database may be damaged, or a newer version of \(AppInfo.name) has changed it. Your videos are safe \
                in the library folder.

                To get them back, quit \(AppInfo.name), move the file “\(LibraryFolder.standard.database.lastPathComponent)” \
                out of that folder, and open \(AppInfo.name) again. Favorites and descriptions will be lost.
                """)
            Text(error.localizedDescription).font(.caption)
        } actions: {
            Button("Show Library Folder") { NSWorkspace.shared.open(AppInfo.supportFolder) }
        }
        .frame(minWidth: 480, minHeight: 300)
    }
}
