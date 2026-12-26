/// A value for every display: a shared one, and exceptions for single displays.
nonisolated struct PerDisplay<Value> {
    /// For all displays without a value of their own, including ones that are connected later.
    private(set) var shared: Value?
    /// Displays stay in here while they are disconnected.
    private(set) var own: [DisplayID: Value] = [:]

    init(shared: Value? = nil, own: [DisplayID: Value] = [:]) {
        self.shared = shared
        self.own = own
    }

    subscript(display: DisplayID) -> Value? { own[display] ?? shared }

    /// Gives all `connected` displays the same value. Disconnected displays keep their own.
    mutating func set(_ value: Value, onAll connected: [DisplayID]) {
        shared = value
        for display in connected { own[display] = nil }
    }

    /// Changes one display. From then on the `connected` ones are independent of each other.
    mutating func set(_ value: Value, on display: DisplayID, among connected: [DisplayID]) {
        for other in connected { own[other] = self[other] }
        own[display] = value
    }

    /// Replaces what the `connected` displays have now.
    mutating func update(_ connected: [DisplayID], with change: (Value) -> Value) {
        if connected.contains(where: { own[$0] == nil }) { shared = shared.map(change) }
        for display in connected { own[display] = own[display].map(change) }
    }

    mutating func remove(where isRemoved: (Value) -> Bool) {
        if shared.map(isRemoved) == true { shared = nil }
        own = own.filter { !isRemoved($0.value) }
    }

    /// Displays whose own value has no counterpart fall back to the shared one.
    func compactMap<Other>(_ transform: (Value) -> Other?) -> PerDisplay<Other> {
        PerDisplay<Other>(shared: shared.flatMap(transform), own: own.compactMapValues(transform))
    }
}

extension PerDisplay: Equatable where Value: Equatable {}
extension PerDisplay: Sendable where Value: Sendable {}
extension PerDisplay: Codable where Value: Codable {}
