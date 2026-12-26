import Foundation
import Observation

/// Looks around in one connector: what was found, and what comes next.
@Observable
final class Browser {
    let connection: Connection
    /// What the user types into the search field.
    var text = "" {
        didSet { if text != oldValue { search(after: .milliseconds(600)) } }
    }
    private(set) var wallpapers: [RemoteWallpaper] = []
    private(set) var isLoading = false
    /// Why nothing more came.
    private(set) var problem: String?
    /// Whether anything was asked yet.
    private(set) var hasBegun = false
    @ObservationIgnored let pictures: RemotePictures

    @ObservationIgnored private var next: String?
    @ObservationIgnored private var known: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let connect: () async throws -> any Connector

    init(connection: Connection, connect: @escaping () async throws -> any Connector) {
        self.connection = connection
        self.connect = connect
        pictures = RemotePictures(connect: connect)
    }

    var hasMore: Bool { next != nil }

    func connector() async throws -> any Connector { try await connect() }

    /// Loads the first page, unless that has happened already.
    func begin() {
        if !hasBegun { search() }
    }

    /// Starts over with the text from the search field.
    ///
    /// - Parameter pause: Waits until the user has stopped typing.
    func search(after pause: Duration = .zero) {
        load(after: pause, startsOver: true)
    }

    /// Loads the next page if there is one. Can be called too often, for example while scrolling.
    func loadMore() {
        guard !isLoading, problem == nil, hasMore else { return }
        load()
    }

    /// Tries again what went wrong.
    func retry() { load(startsOver: wallpapers.isEmpty) }

    private func load(after pause: Duration = .zero, startsOver: Bool = false) {
        task?.cancel()
        hasBegun = true
        isLoading = true
        problem = nil
        let text = text.trimmingCharacters(in: .whitespaces), page = startsOver ? nil : next
        task = Task {
            do {
                try await Task.sleep(for: pause)
                let result = try await connect().wallpapers(matching: text, page: page)
                try Task.checkCancellation()
                if startsOver {
                    wallpapers = []
                    known = []
                }
                // Between two pages, things can move. Nothing may appear twice.
                wallpapers += result.wallpapers.filter { known.insert($0.id).inserted }
                next = result.next
            } catch is CancellationError {
                // The next search has begun already.
                return
            } catch {
                if Task.isCancelled { return }
                if startsOver {
                    (wallpapers, known, next) = ([], [], nil)
                }
                problem = error.localizedDescription
            }
            isLoading = false
        }
    }
}
