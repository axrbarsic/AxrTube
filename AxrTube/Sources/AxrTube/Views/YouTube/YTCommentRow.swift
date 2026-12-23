#if os(iOS)
import SwiftUI
import AxrTubeCore

struct YTCommentRow: View {
    let comment: Comment

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            GatedAsyncImage(url: comment.authorAvatarURL) { phase in
                if let picture = phase.image { picture.resizable().scaledToFill() } else { YTColor.chip }
            }
            .frame(width: 32, height: 32)
            .clipShape(.circle)
            VStack(alignment: .leading, spacing: 5) {
                Text("\(comment.author) · \(comment.publishedTime)")
                    .font(.system(size: 12))
                    .foregroundStyle(YTColor.secondaryText)
                Text(TimeLink.text(comment.text)).font(.system(size: 14)).tint(YTColor.accent)
                if !comment.likeCount.isEmpty {
                    Label(comment.likeCount, systemImage: "hand.thumbsup")
                        .font(.system(size: 12))
                        .foregroundStyle(YTColor.secondaryText)
                }
            }
        }
    }
}
#endif
