import Foundation
import Observation

/// Ролики каналов, добавленных ссылкой: без аккаунта и в одном списке, новые сверху.
@MainActor @Observable
public final class RSSFeedsModel {
    public enum AddingProblem: LocalizedError {
        case notChannelLink, alreadyAdded, noAnswer

        public var errorDescription: String? {
            switch self {
            case .notChannelLink: "Нужна ссылка вида youtube.com/channel/UC… или ссылка на RSS-ленту канала."
            case .alreadyAdded: "Этот канал уже добавлен."
            case .noAnswer: "Лента не открылась. Проверьте ссылку и интернет."
            }
        }
    }

    public private(set) var feeds: [RSSFeedInfo] = []
    public private(set) var videos: [Video] = []

    private let loader = ListLoader()
    private let store: RSSFeedStore
    private let read: @Sendable (URL) async throws -> ChannelFeed

    public convenience init() {
        self.init(store: .shared) { url in
            let (data, response) = try await TrafficSession.shared.data(from: url, .catalog)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return ChannelFeed(reading: data, channel: RSSFeedInfo.channelId(from: url) ?? "")
        }
    }

    init(store: RSSFeedStore, read: @escaping @Sendable (URL) async throws -> ChannelFeed) {
        (self.store, self.read) = (store, read)
    }

    public var isLoading: Bool { loader.stage != nil }
    /// Хотя бы одна лента не открылась; остальные всё равно показаны.
    public var error: (any Error)? { loader.failure }

    public func load() async {
        await loader.start(.first) { [self] in
            feeds = await store.feeds
            let answers = await withTaskGroup(of: Result<[Video], any Error>.self) { group in
                for feed in feeds where feed.isActive {
                    group.addTask { [read] in
                        do { return .success(try await read(feed.feedURL).videos) } catch { return .failure(error) }
                    }
                }
                var answers: [Result<[Video], any Error>] = []
                for await answer in group { answers.append(answer) }
                return answers
            }
            try Task.checkCancellation()
            let found = answers.flatMap { (try? $0.get()) ?? [] }
            // Без сети прежний список полезнее пустого.
            if !found.isEmpty || answers.isEmpty { videos = VideoPublicationSortPolicy.sorted(found.new(), for: .rss) }
            for case .failure(let problem) in answers { loader.report(problem) }
        }.value
    }

    /// Название берётся из самой ленты; заодно видно, что ссылка рабочая.
    public func add(_ link: String) async throws {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let typed = URL(string: link.contains("://") ? link : "https://\(link)"),
              let address = ShareIntentInbox.canonicalRSSFeedURL(from: typed) else { throw AddingProblem.notChannelLink }
        guard let title = try? await read(address).title else { throw AddingProblem.noAnswer }
        guard await store.add(RSSFeedInfo(title: title, feedURL: address)) else { throw AddingProblem.alreadyAdded }
        await load()
    }

    public func remove(_ feed: RSSFeedInfo) async {
        await store.remove(feed.id)
        await load()
    }

    public func setActive(_ feed: RSSFeedInfo, to isActive: Bool) async {
        await store.setActive(feed.id, to: isActive)
        await load()
    }
}
