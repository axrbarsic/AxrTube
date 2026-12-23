#if os(iOS)
import Foundation
import Observation
import AxrTubeCore

/// Owner row state for the watch page. Signed-in accounts subscribe on
/// YouTube; guests follow the channel locally (the app's guest subscriptions).
@MainActor
@Observable
final class YTWatchOwnerModel {
    private(set) var info = WatchOwnerInfo()
    private(set) var isSubscribed = false
    private(set) var isChanging = false
    private var generation = UUID()

    func load(video: Video, api: InnerTubeAPI, auth: AuthSessionSnapshot, allowsNetwork: Bool = true) async {
        let request = UUID()
        generation = request
        info = WatchOwnerInfo(channelId: video.channelId, channelTitle: video.channelTitle)
        isSubscribed = false
        isChanging = false
        if !auth.isSignedIn, let channelID = video.channelId {
            let local = await LocalSubscriptionStore.shared.isFollowing(channelID)
            guard generation == request, !Task.isCancelled else { return }
            isSubscribed = local
        }
        // Счётчики и аватар стоят около 100 КБ на ролик.
        guard allowsNetwork, let fetched = try? await api.fetchWatchOwner(videoId: video.id, signedIn: auth.isSignedIn),
              generation == request, !Task.isCancelled else { return }
        info.avatarURL = fetched.avatarURL ?? info.avatarURL
        info.subscriberText = fetched.subscriberText
        info.likeCountText = fetched.likeCountText
        if info.channelId == nil { info.channelId = fetched.channelId }
        if auth.isSignedIn, let subscribed = fetched.isSubscribed { isSubscribed = subscribed }
        if !auth.isSignedIn, video.channelId == nil, let channelID = info.channelId {
            let local = await LocalSubscriptionStore.shared.isFollowing(channelID)
            guard generation == request, !Task.isCancelled else { return }
            isSubscribed = local
        }
    }

    /// Returns a message for the toast, or nil when nothing should be shown.
    func toggleSubscription(api: InnerTubeAPI, signedIn: Bool) async -> String? {
        guard let channelID = info.channelId, !channelID.isEmpty, !isChanging else { return nil }
        isChanging = true
        let request = generation
        defer { if generation == request { isChanging = false } }
        let target = !isSubscribed
        do {
            try await ChannelSubscriptionService(api: api).setSubscribed(
                target,
                to: LocalChannel(id: channelID, title: info.channelTitle ?? "", thumbnailURL: info.avatarURL),
                signedIn: signedIn
            )
        } catch {
            return generation == request ? "Не удалось изменить подписку" : nil
        }
        guard generation == request else { return nil }
        isSubscribed = target
        return target ? "Подписка оформлена" : "Подписка отменена"
    }
}
#endif
