import AppKit
import IOSurface
import Testing
@testable import KineticWall

/// Stands in for macOS's `WallpaperAgent`: asks the same questions, over a real connection and with Apple's own
/// objects.
///
/// One difference remains. macOS gives an extension a special kind of connection, on which some functions crash. So a
/// new version of the extension also has to be tried with the real agent.
@MainActor
final class PretendAgent {
    enum Mode: String {
        case desktop = "default"
        case locked
    }

    static let size = CGSize(width: 320, height: 180)

    private let listener = NSXPCListener.anonymous()
    private let door: Door
    private let connection: NSXPCConnection
    private let agent: AnyObject
    private var windows: [NSWindow] = []

    init(surfaces: LockScreenSurfaces) throws {
        let questions = try #require(WallpaperInterface.questions(), "This macOS has no wallpaper interface")
        door = Door(handler: WallpaperHandler(surfaces: surfaces))
        listener.delegate = door
        listener.resume()
        connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        connection.remoteObjectInterface = NSXPCInterface(with: questions)
        connection.resume()
        agent = connection.remoteObjectProxy as AnyObject
    }

    /// Closes the windows and the connection.
    func leave() {
        windows.forEach { $0.close() }
        connection.invalidate()
        listener.invalidate()
    }

    // MARK: - Questions

    /// The number of the surface for a place.
    func surface(
        for place: UUID, _ mode: Mode = .desktop, size: CGSize = size, display: UInt32 = CGMainDisplayID(), isPreview: Bool = false
    ) async throws -> UInt32 {
        let request = try creationRequest(mode, size: size, display: display, isPreview: isPreview), id = id(of: place)
        let answer = try await ask { askForSurface($0, id, request, $1) }
        return try #require(WallpaperInterface.value("rawValue", in: answer) as? UInt32)
    }

    func update(_ place: UUID, _ mode: Mode, isSuspended: Bool = false, size: CGSize = size) async throws {
        let request = PrivateObject.make("WallpaperUpdateRequestXPC", entry: "WallpaperUpdateRequest", .object([
            "presentationMode": .choice(mode.rawValue), "activityState": Self.activity(isSuspended: isSuspended),
            "systemAppearance": .choice("light"), "debugBackgrounds": .flag(false), "configuration": .data(Data()),
            "destination": try Self.destination(size: size, display: CGMainDisplayID()),
        ]))
        try #require(request != nil)
        let id = id(of: place)
        try await done { ($0 as any PlainQuestions).update(id, request, reply: $1) }
    }

    func invalidate(_ place: UUID) async throws {
        let id = id(of: place)
        try await done { $0.invalidate(id, reply: $1) }
    }

    func stillPicture(of place: UUID) async throws -> IOSurface {
        let id = id(of: place), object = try await ask { askForStillPicture($0, id, $1) }
        let field = try #require(class_getInstanceVariable(type(of: object), "rawValue"))
        let raw = Unmanaged.passUnretained(object).toOpaque().load(fromByteOffset: ivar_getOffset(field), as: UnsafeRawPointer?.self)
        return Unmanaged<IOSurface>.fromOpaque(try #require(raw, "The picture is empty")).takeUnretainedValue()
    }

    func settings() async throws -> NSObject { try await ask { askForSettings($0, $1) } }

    /// Asks everything that has no meaning for us. Returns the questions that got no answer.
    func askTheRest() async -> [String] {
        var silent: [String] = []
        func note(_ name: String, _ question: () async throws -> Void) async {
            do { try await question() } catch { silent.append("\(name): \(error)") }
        }
        for (name, question) in Self.privateRest { await note(name) { _ = try await answer(question) } }
        for (name, question) in Self.plainRest { await note(name) { try await done(question) } }
        return silent
    }

    private static let privateRest: [(String, (AnyObject, @escaping @Sendable (Any?, (any Error)?) -> Void) -> Void)] = [
        ("add a choice", { askToAddChoice($0, $1) }), ("migrate a choice", { askToMigrateChoice($0, $1) }), ("debug", { askForDebug($0, $1) }),
    ]

    private static let plainRest: [(String, (any PlainQuestions, @escaping PlainQuestions.Done) -> Void)] = [
        ("remove a choice", { $0.removeChoice(nil, reply: $1) }), ("choices changed", { $0.choicesChanged(nil, reply: $1) }),
        ("restore choices", { $0.restoreChoices(nil, reply: $1) }), ("migrate", { $0.migrate(nil, nil, reply: $1) }),
        ("menu", { $0.menuAction("a", "b", reply: $1) }), ("download", { $0.download(nil, reply: $1) }),
        ("pause", { $0.pauseDownload(nil, reply: $1) }), ("resume", { $0.resumeDownload(nil, reply: $1) }),
        ("cancel", { $0.cancelDownload(nil, reply: $1) }), ("remove a download", { $0.removeDownload(nil, reply: $1) }),
        ("skip", { $0.skip(nil, reply: $1) }), ("notification", { $0.notification("test", reply: $1) }),
        ("is downloaded", { agent, done in agent.isDownloaded(nil) { answer, error in done(answer == true ? error : NSError(domain: "wrong", code: 1)) } }),
        ("can skip", { agent, done in agent.canSkip(nil) { _, error in done(error) } }),
    ]

    // MARK: - Showing

    /// Shows a surface in a window, as macOS does on the Lock Screen.
    func window(showing number: UInt32) throws -> NSWindow {
        let host = try #require((NSClassFromString("CALayerHost") as? CALayer.Type)?.init())
        host.setValue(NSNumber(value: number), forKey: "contextId")
        let window = WallpaperWindow(frame: CGRect(origin: .zero, size: Self.size))
        let view = try #require(window.contentView)
        view.wantsLayer = true
        try #require(view.layer).addSublayer(host)
        window.orderFrontRegardless()
        windows.append(window)
        return window
    }

    // MARK: - Apple's objects

    private func id(of place: UUID) -> NSObject? {
        PrivateObject.make("WallpaperIDXPC", entry: "WallpaperID", .object(["id": .text(place.uuidString)]))
    }

    private static func activity(isSuspended: Bool) -> Blueprint { .choice(isSuspended ? "suspended" : "active") }

    private static func destination(size: CGSize, display: UInt32) throws -> Blueprint {
        let colors = try #require(CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList())
        return .object([
            "size": .list([.number(Int(size.width)), .number(Int(size.height))]), "scaleFactor": .number(1),
            "directDisplayID": .number(Int(display)),
            "colorSpace": .data(try PropertyListSerialization.data(fromPropertyList: colors, format: .binary, options: 0)),
        ])
    }

    private func creationRequest(_ mode: Mode, size: CGSize, display: UInt32, isPreview: Bool) throws -> NSObject {
        let type: AnyClass = try #require(NSClassFromString("WallpaperCreationRequestXPC"))
        let carrier = RequestCarrier(content: .object([
            "configuration": .data(Data("current".utf8)), "debugBackgrounds": .flag(false), "isPreview": .flag(isPreview),
            "presentationMode": .choice(mode.rawValue), "activityState": Self.activity(isSuspended: false),
            "systemAppearance": .choice("light"), "destination": try Self.destination(size: size, display: display),
        ]))
        let reader = try NSKeyedUnarchiver(forReadingFrom: NSKeyedArchiver.archivedData(withRootObject: carrier, requiringSecureCoding: true))
        reader.setClass(type, forClassName: NSStringFromClass(RequestCarrier.self))
        reader.decodingFailurePolicy = .setErrorAndReturn
        let request = reader.decodeObject(of: [type], forKey: NSKeyedArchiveRootObjectKey) as? NSObject
        return try #require(request, "macOS refuses the request: \(String(describing: reader.error))")
    }

    // MARK: - Waiting for answers

    private func answer(_ question: (AnyObject, @escaping @Sendable (Any?, (any Error)?) -> Void) -> Void) async throws -> NSObject? {
        let answer: Box = try await within(.seconds(5)) { finish in question(agent) { finish(Box(object: $0 as? NSObject, error: $1)) } }
        if let error = answer.error { throw error }
        return answer.object
    }

    private func ask(_ question: (AnyObject, @escaping @Sendable (Any?, (any Error)?) -> Void) -> Void) async throws -> NSObject {
        try #require(try await answer(question))
    }

    private func done(_ question: (any PlainQuestions, @escaping PlainQuestions.Done) -> Void) async throws {
        let plain = unsafeBitCast(agent, to: (any PlainQuestions).self)
        let answer: Box = try await within(.seconds(5)) { finish in question(plain) { finish(Box(object: nil, error: $0)) } }
        if let error = answer.error { throw error }
    }

    private func within<Value: Sendable>(_ time: Duration, _ start: (@escaping @Sendable (Value) -> Void) -> Void) async throws -> Value {
        let (values, value) = AsyncStream.makeStream(of: Value.self)
        start { value.yield($0); value.finish() }
        let timeout = Task { try await Task.sleep(for: time); value.finish() }
        defer { timeout.cancel() }
        for await value in values { return value }
        throw Silence()
    }

    struct Silence: Error {}
    private struct Box: @unchecked Sendable { let object: NSObject?; let error: (any Error)? }
}

/// The questions whose answers are plain. Written down once more only to be able to ask them.
@objc protocol PlainQuestions {
    typealias Done = @Sendable (NSError?) -> Void
    @objc(updateWithId:request:reply:) func update(_ id: NSObject?, _ request: NSObject?, reply: @escaping Done)
    @objc(invalidateWithId:reply:) func invalidate(_ id: NSObject?, reply: @escaping Done)
    @objc(removeChoiceRequestWithChoiceRequest:reply:) func removeChoice(_ request: NSObject?, reply: @escaping Done)
    @objc(selectedChoicesDidChangeFor:reply:) func choicesChanged(_ choices: NSObject?, reply: @escaping Done)
    @objc(restoreSelectedChoicesFor:reply:) func restoreChoices(_ choices: NSObject?, reply: @escaping Done)
    @objc(migrateFrom:to:reply:) func migrate(_ old: NSObject?, _ new: NSObject?, reply: @escaping Done)
    @objc(invokeContextMenuActionWithMenuItemID:groupItemID:reply:) func menuAction(_ item: NSString?, _ group: NSString?, reply: @escaping Done)
    @objc(isChoiceDownloadedWith:reply:) func isDownloaded(_ choice: NSObject?, reply: @escaping @Sendable (NSNumber?, NSError?) -> Void)
    @objc(downloadWithChoiceID:reply:) @discardableResult func download(_ choice: NSObject?, reply: @escaping Done) -> Progress?
    @objc(pauseDownloadFor:reply:) func pauseDownload(_ choice: NSObject?, reply: @escaping Done)
    @objc(resumeDownloadFor:reply:) func resumeDownload(_ choice: NSObject?, reply: @escaping Done)
    @objc(cancelDownloadFor:reply:) func cancelDownload(_ choice: NSObject?, reply: @escaping Done)
    @objc(removeDownloadFor:reply:) func removeDownload(_ choice: NSObject?, reply: @escaping Done)
    @objc(canSkipShuffledContentWithId:reply:) func canSkip(_ id: NSObject?, reply: @escaping @Sendable (Bool, NSError?) -> Void)
    @objc(skipShuffledContentWithId:reply:) func skip(_ id: NSObject?, reply: @escaping Done)
    @objc(handleNotificationWithNamed:reply:) func notification(_ name: NSString?, reply: @escaping Done)
}

private final class Door: NSObject, NSXPCListenerDelegate, Sendable {
    let handler: WallpaperHandler
    init(handler: WallpaperHandler) { self.handler = handler }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard let questions = WallpaperInterface.questions() else { return false }
        connection.exportedInterface = NSXPCInterface(with: questions)
        connection.exportedObject = handler
        connection.resume()
        return true
    }
}

/// Unlike the others, Apple's request for a surface has two entries: a list of files, and the rest.
@objc(KineticWallTestsRequestCarrier)
private final class RequestCarrier: NSObject, NSSecureCoding {
    static let supportsSecureCoding = true
    let content: Blueprint
    init(content: Blueprint) { self.content = content }
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) {
        coder.encode([] as NSArray, forKey: "files")
        try? (coder as? NSKeyedArchiver)?.encodeEncodable(content, forKey: "codable")
    }
}
