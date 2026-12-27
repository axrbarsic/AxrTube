import Foundation
import AxrTubeCore

extension ChannelAvatarCache {
    /// Аватар канала для карточки, в ответе на которую YouTube его не прислал.
    func avatar(for video: Video, api: InnerTubeAPI) async -> URL? {
        guard PlaybackPolicy.current.allows(.thumbnail), video.channelAvatarURL == nil,
              let id = video.channelId, !id.isEmpty else { return nil }
        if let known = known(id) { return known }
        // Канал, пролистанный мимо, YouTube не беспокоит.
        try? await Task.sleep(for: .seconds(0.4))
        guard !Task.isCancelled else { return nil }
        return await avatar(for: id) { try? await api.channelAvatar(id) }
    }
}
