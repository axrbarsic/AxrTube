import AxrTubeCore

/// Подписка на канал: с аккаунтом — на YouTube, без него — на этом устройстве.
struct ChannelSubscriptionService {
    let api: InnerTubeAPI

    func setSubscribed(_ subscribed: Bool, to channel: LocalChannel, signedIn: Bool) async throws {
        switch (signedIn, subscribed) {
        case (true, true): try await api.subscribe(channelId: channel.id)
        case (true, false): try await api.unsubscribe(channelId: channel.id)
        case (false, true): await LocalSubscriptionStore.shared.follow(channel)
        case (false, false): await LocalSubscriptionStore.shared.unfollow(channelId: channel.id)
        }
    }
}
