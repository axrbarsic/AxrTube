import Foundation
import Observation

/// Единственный источник полоски просмотренного: все страницы и оба режима спрашивают только его.
@MainActor @Observable
public final class WatchedLibrary {
    public static let shared = WatchedLibrary()

    private var states: [String: VideoStateStore.State] = [:]
    private let store: VideoStateStore
    @ObservationIgnored private var watching: Task<Void, Never>?

    public init(store: VideoStateStore = .shared) {
        self.store = store
        let changes = NotificationCenter.default.notifications(named: .videoStateDidChange).map { _ in }
        watching = Task { [weak self] in
            await self?.reload()
            for await _ in changes { await self?.reload() }
        }
    }

    deinit { watching?.cancel() }

    public func progress(_ id: String, length: TimeInterval? = nil) -> WatchedProgress? {
        WatchedProgress(states[id], length: length)
    }

    /// Начатые ролики и досмотрен ли каждый до конца.
    public var completion: [String: Bool] { states.mapValues(\.isCompleted) }

    private func reload() async {
        let fresh = await store.all()
        if fresh != states { states = fresh }
    }
}
