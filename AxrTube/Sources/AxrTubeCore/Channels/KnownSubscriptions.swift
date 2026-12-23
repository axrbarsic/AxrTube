import Foundation

/// Что YouTube уже говорил о подписках аккаунта. Верная кнопка видна сразу и без сети,
/// а свежий ответ потом её уточняет.
@MainActor
public final class KnownSubscriptions {
    public static let shared = KnownSubscriptions()

    private var channels: [String: Bool]
    private let saved: SavedValue<[String: Bool]>

    init(defaults: UserDefaults = .standard) {
        saved = SavedValue("axr_known_subscriptions", in: defaults)
        channels = saved.load() ?? [:]
    }

    /// `nil`, если о канале ещё не спрашивали.
    public subscript(channel: String) -> Bool? { channels[channel] }

    public func remember(_ isSubscribed: Bool, for channel: String) {
        guard channels[channel] != isSubscribed else { return }
        channels[channel] = isSubscribed
        saved.save(channels)
    }

    /// Список YouTube бывает неполным: кого в нём нет, тот не обязательно отписан.
    public func remember(followed: [String]) {
        let new = followed.filter { channels[$0] != true }
        guard !new.isEmpty else { return }
        for channel in new { channels[channel] = true }
        saved.save(channels)
    }

    /// Подписки принадлежат аккаунту: после выхода их помнить нельзя.
    public func forget() {
        guard !channels.isEmpty else { return }
        channels = [:]
        saved.save(channels)
    }
}
