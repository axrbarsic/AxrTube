import Foundation

/// Подписки без аккаунта. Хранятся только на этом устройстве.
public actor LocalSubscriptionStore {
    public static let shared = LocalSubscriptionStore(defaults: .standard)

    private var channels: [String: LocalChannel] { didSet { saved.save(channels) } }
    private let saved: SavedValue<[String: LocalChannel]>

    private init(defaults: UserDefaults) {
        saved = SavedValue("axr_local_subscriptions", in: defaults)
        channels = saved.load() ?? [:]
    }

    /// Отдельное хранилище для тестов.
    init(suiteName: String) { self.init(defaults: UserDefaults(suiteName: suiteName) ?? .standard) }

    public func isFollowing(_ channelId: String) -> Bool { channels.keys.contains(channelId) }

    /// По алфавиту; у одноимённых каналов порядок задаёт идентификатор.
    public func allChannels() -> [LocalChannel] {
        channels.values.sorted { left, right in
            switch left.title.localizedCaseInsensitiveCompare(right.title) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: left.id < right.id
            }
        }
    }

    /// Недавние подписки сверху.
    public func allChannelsSortedBySubscriptionDate() -> [LocalChannel] {
        channels.values.sorted { $1.addedAt < $0.addedAt }
    }

    /// Повторная подписка не меняет дату первой.
    public func follow(_ channel: LocalChannel) {
        if !isFollowing(channel.id) { channels[channel.id] = channel }
    }

    public func unfollow(channelId: String) { channels[channelId] = nil }

    /// Канал мог сменить название или картинку. Пустой ответ ничего не стирает.
    public func updateMetadata(channelId: String, title: String?, thumbnailURL: URL?) {
        guard var channel = channels[channelId] else { return }
        if let title, !title.isEmpty { channel.title = title }
        channel.thumbnailURL = thumbnailURL ?? channel.thumbnailURL
        channels[channelId] = channel
    }
}
