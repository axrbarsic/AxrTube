import Foundation
import AxrTubeCore

/// Отзыв «Не интересует»: сообщает YouTube и убирает ролик из ленты.
struct FeedFeedbackService {
    let api: InnerTubeAPI

    func sendNotInterested(in video: Video) async {
        if let token = video.notInterestedToken {
            try? await api.sendFeedback(token: token)
        } else {
            try? await api.sendFeedbackForVideo(videoId: video.id, iconType: "NOT_INTERESTED")
        }
        await MainActor.run {
            NotificationCenter.default.post(name: .hideVideoFromFeed, object: nil, userInfo: ["videoId": video.id])
        }
    }
}
