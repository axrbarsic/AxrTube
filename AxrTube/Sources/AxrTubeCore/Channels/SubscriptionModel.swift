import Foundation
import Observation

/// Подписка на один канал: с аккаунтом — на YouTube, без него — на этом устройстве.
@MainActor @Observable
public final class SubscriptionModel {
    /// `nil`, пока это неизвестно: «не знаю» нельзя показывать как «не подписан».
    public private(set) var isSubscribed: Bool?
    public private(set) var isChanging = false
    /// Телевизионный ответ называет канал, даже если лента его не прислала.
    public private(set) var channelID: String?

    /// Меняется при открытии другого канала и при каждом нажатии: опоздавший ответ не нужен.
    @ObservationIgnored private var attempt = 0
    private let known: KnownSubscriptions
    private let local: LocalSubscriptionStore

    public init(known: KnownSubscriptions = .shared, local: LocalSubscriptionStore = .shared) {
        (self.known, self.local) = (known, local)
    }

    /// `video` — любой ролик канала: YouTube сообщает о подписке в ответе о ролике.
    public func open(channel: String?, video: String?, api: InnerTubeAPI, auth: AuthSessionSnapshot) async {
        attempt += 1
        let mine = attempt
        let channel = channel.flatMap { $0.isEmpty ? nil : $0 }
        if channel == nil || channel != channelID { isSubscribed = nil }
        (channelID, isChanging) = (channel, false)

        guard auth.isSignedIn else {
            guard let channel else { return }
            let isFollowed = await local.isFollowing(channel)
            if mine == attempt { isSubscribed = isFollowed }
            return
        }
        isSubscribed = channel.flatMap { known[$0] }
        await api.applyAuthSnapshot(auth)
        guard auth.accessToken != nil, let video, let answer = try? await api.subscription(ofVideo: video),
              mine == attempt else { return }
        // У совместного ролика кнопка может относиться к другому автору.
        if let channel, channel != answer.channelID { return }
        (channelID, isSubscribed) = (answer.channelID, answer.isSubscribed)
        known.remember(answer.isSubscribed, for: answer.channelID)
    }

    /// Возвращает новое состояние; `nil`, если менять нечего или уже открыт другой канал.
    public func toggle(title: String, picture: URL?, api: InnerTubeAPI, signedIn: Bool) async throws -> Bool? {
        guard let channelID, let isSubscribed, !isChanging else { return nil }
        attempt += 1
        let mine = attempt, target = !isSubscribed
        isChanging = true
        defer { if mine == attempt { isChanging = false } }
        do {
            switch (signedIn, target) {
            case (true, true): try await api.subscribe(channelId: channelID)
            case (true, false): try await api.unsubscribe(channelId: channelID)
            case (false, true): await local.follow(LocalChannel(id: channelID, title: title, thumbnailURL: picture))
            case (false, false): await local.unfollow(channelId: channelID)
            }
        } catch {
            if mine == attempt { throw error }
            return nil
        }
        if signedIn { known.remember(target, for: channelID) }
        guard mine == attempt else { return nil }
        self.isSubscribed = target
        return target
    }
}
