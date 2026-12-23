

/// Generation gate for the process-wide Now Playing owner. Async artwork,
/// finalisation, or teardown callbacks may only publish/clear the source whose
/// token they captured; a callback from an older track is ignored.
public struct NowPlayingSourceState: Equatable, Sendable {
    public private(set) var generation: UInt64 = 0
    public private(set) var itemKey: String?

    public init() {}

    @discardableResult
    public mutating func activate(itemKey: String) -> UInt64 {
        if self.itemKey != itemKey {
            generation &+= 1
            self.itemKey = itemKey
        }
        return generation
    }

    public func accepts(generation: UInt64, itemKey: String) -> Bool {
        self.generation == generation && self.itemKey == itemKey
    }

    public mutating func clear(generation: UInt64) -> Bool {
        guard self.generation == generation, itemKey != nil else { return false }
        self.generation &+= 1
        itemKey = nil
        return true
    }
}
