import ExtensionFoundation
import Foundation
import OSLog

/// Connects macOS with the answers.
///
/// No check of the caller is needed: the connection exists only between the extension and the program that
/// started it, and only macOS may start a wallpaper extension. The usual check, `setCodeSigningRequirement`,
/// even crashes on such a connection (macOS 27.3.1).
struct WallpaperConnection: AppExtensionConfiguration {
    nonisolated func accept(connection: NSXPCConnection) -> Bool {
        let differences = WallpaperInterface.differences()
        guard differences.isEmpty, let questions = WallpaperInterface.questions() else {
            Logger.lockScreen.error("This macOS is different: \(differences.joined(separator: ", "), privacy: .public)")
            return false
        }
        connection.exportedInterface = NSXPCInterface(with: questions)
        connection.exportedObject = WallpaperHandler()
        connection.invalidationHandler = { Logger.lockScreen.info("macOS has closed the connection") }
        connection.resume()
        Logger.lockScreen.notice("macOS has connected")
        return true
    }
}
