#if os(iOS)
import Foundation
import Observation
import AxrTubeCore

/// Строка канала под плеером: название, счётчики и подписка.
@MainActor
@Observable
final class YTWatchOwnerModel {
    private(set) var info = WatchOwnerInfo()
    let subscription = SubscriptionModel()
    private var generation = UUID()

    func load(video: Video, api: InnerTubeAPI, auth: AuthSessionSnapshot, allowsNetwork: Bool = true) async {
        let request = UUID()
        generation = request
        info = WatchOwnerInfo(channelId: video.channelId, channelTitle: video.channelTitle)
        // Подписка стоит меньше килобайта, поэтому её спрашиваем и в боевом режиме.
        async let subscribed: Void = subscription.open(channel: video.channelId, video: video.id, api: api, auth: auth)
        // Счётчики и аватар стоят около 100 КБ на ролик.
        if allowsNetwork, let fetched = try? await api.fetchWatchOwner(videoId: video.id),
           generation == request, !Task.isCancelled {
            info.avatarURL = fetched.avatarURL ?? info.avatarURL
            info.subscriberText = fetched.subscriberText
            info.likeCountText = fetched.likeCountText
            if info.channelId == nil { info.channelId = fetched.channelId }
        }
        await subscribed
        guard generation == request, !Task.isCancelled else { return }
        if info.channelId == nil { info.channelId = subscription.channelID }
        // Гостю канал без адреса из ленты становится известен только из полного ответа.
        if !auth.isSignedIn, subscription.channelID == nil, let channel = info.channelId {
            await subscription.open(channel: channel, video: video.id, api: api, auth: auth)
        }
    }

    /// Сообщение для показа внизу экрана; `nil`, если говорить нечего.
    func toggleSubscription(video: Video, api: InnerTubeAPI, auth: AuthSessionSnapshot) async -> String? {
        guard subscription.isSubscribed != nil else {
            await subscription.open(channel: info.channelId, video: video.id, api: api, auth: auth)
            return subscription.isSubscribed == nil ? "Не удалось узнать о подписке" : nil
        }
        do {
            let target = try await subscription.toggle(title: info.channelTitle ?? "", picture: info.avatarURL,
                                                       api: api, signedIn: auth.isSignedIn)
            return target.map { $0 ? "Подписка оформлена" : "Подписка отменена" }
        } catch {
            return "Не удалось изменить подписку"
        }
    }
}
#endif
