import Foundation

/// Calls `action` when a file in a folder is replaced, added or removed, until this object is released.
final class FolderWatcher {
    private let source: any DispatchSourceFileSystemObject

    /// Nil if the folder can't be opened.
    init?(_ folder: URL, action: @escaping @MainActor () -> Void) {
        // Only for events, so that the folder can still be moved or deleted.
        let descriptor = open(folder.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { action() } }
        source.setCancelHandler { close(descriptor) }
        source.activate()
    }

    isolated deinit { source.cancel() }
}
