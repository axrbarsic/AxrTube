import Foundation
import AxrTubeCore

extension ChannelAvatarCache {
    /// Аватар канала для карточки, в ответе на которую YouTube его не прислал.
    func avatar(for video: Video, api: InnerTubeAPI) async -> URL? {
        guard PlaybackPolicy.current.allows(.thumbnail), video.channelAvatarURL == nil,
              let id = video.channelId, !id.isEmpty, !id.hasPrefix("@") else { return nil }
        return await avatar(for: id) { try? await api.channelAvatar(id) }
    }
}
