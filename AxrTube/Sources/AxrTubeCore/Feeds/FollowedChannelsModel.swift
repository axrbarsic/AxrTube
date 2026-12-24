import Foundation
import Observation

/// Каналы, на которые подписан пользователь: из аккаунта, а у гостя с этого устройства.
@MainActor @Observable
public final class FollowedChannelsModel {
    public private(set) var channels: [Channel] = []
    /// Первый ответ получен, пусть даже пустой.
    public private(set) var isLoaded = false

    private var account = AccountWatch()
    private let loader = ListLoader()
    private let catalog: any YouTubeCatalog
    private let store: LocalSubscriptionStore
    private let known: KnownSubscriptions
    @ObservationIgnored private var avatars: Task<Void, Never>?

    public init(catalog: any YouTubeCatalog, store: LocalSubscriptionStore = .shared,
                known: KnownSubscriptions = .shared) {
        (self.catalog, self.store, self.known) = (catalog, store, known)
    }

    public var isLoading: Bool { loader.stage != nil }
    public var error: (any Error)? { loader.failure }

    public func open(as snapshot: AuthSessionSnapshot) async {
        if let change = account.accept(snapshot) {
            if change != .none {
                loader.stop()
                avatars?.cancel()
                (channels, isLoaded) = ([], false)
            }
            await catalog.applyAuthSnapshot(snapshot)
            guard !Task.isCancelled, account.generation == snapshot.generation else { return }
        }
        // Гость мог подписаться на канал, пока экран был закрыт, а список лежит рядом.
        if !account.hasKey || !isLoaded, loader.stage == nil, loader.failure == nil { load() }
    }

    public func refresh() async { await load().value }

    @discardableResult
    private func load() -> Task<Void, Never> {
        avatars?.cancel()
        return loader.start(.first) { [self] in
            let found = if account.hasKey {
                try await within(.seconds(20)) { [catalog] in try await catalog.followedChannels() }
            } else {
                await store.allChannels().map { $0.toChannel() }
            }
            try Task.checkCancellation()
            let known = Dictionary(channels.map { ($0.id, $0.thumbnailURL) }) { first, _ in first }
            channels = SubscribedChannelCatalogPolicy.sortedDeduplicated(found).map { channel in
                var channel = channel
                channel.thumbnailURL = channel.thumbnailURL ?? known[channel.id].flatMap(\.self)
                return channel
            }
            isLoaded = true
            if account.hasKey {
                self.known.remember(followed: channels.map(\.id))
                findAvatars()
            }
        }
    }

    /// Список подписок приходит без картинок, за каждой нужен отдельный запрос.
    private func findAvatars() {
        let missing = channels.filter { $0.thumbnailURL == nil }.map(\.id)
        guard !missing.isEmpty, PlaybackPolicy.current.allows(.thumbnail) else { return }
        avatars = Task { [weak self, catalog] in
            await withTaskGroup(of: (String, URL?).self) { group in
                var waiting = missing.makeIterator()
                func ask() {
                    guard let id = waiting.next() else { return }
                    group.addTask { (id, try? await catalog.channelAvatar(id)) }
                }
                for _ in 0..<LocalSubscriptionFeedService.concurrentChannels { ask() }
                for await (id, picture) in group {
                    guard !Task.isCancelled, let self else { return group.cancelAll() }
                    if let picture, let place = self.channels.firstIndex(where: { $0.id == id }) {
                        self.channels[place].thumbnailURL = picture
                    }
                    ask()
                }
            }
        }
    }
}
