#if os(iOS)
import SwiftUI
import AxrTubeCore

/// YouTube comments panel: server model.sort chips, endless list, expandable model.replies.
struct YTCommentsSheet: View {
    let videoID: String
    var onClose: (() -> Void)? = nil

    @Environment(\.innerTubeAPI) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var model = CommentsModel()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(YTColor.divider)
            content
        }
        .background(YTColor.background)
        .task(id: videoID) { await model.start(videoID: videoID, api: api) }
        .onDisappear { model.stop() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Комментарии").font(.system(size: 18, weight: .bold))
                Spacer()
                Button { if let onClose { onClose() } else { dismiss() } } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .medium)).frame(width: 40, height: 40)
                }
                .accessibilityLabel("Закрыть")
            }
            if model.page.sortOptions.count > 1 {
                HStack(spacing: 8) {
                    ForEach(model.page.sortOptions) { option in
                        let selected = option == (model.sort ?? model.page.sortOptions.first)
                        Button {
                            guard !selected else { return }
                            Task { await model.reload(option) }
                        } label: {
                            Text(option.title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(selected ? YTColor.chipSelectedText : YTColor.primaryText)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(selected ? YTColor.chipSelected : YTColor.chip, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isLoading)
                    }
                }
            }
        }
        .foregroundStyle(YTColor.primaryText)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var content: some View {
        if model.isLoading && model.page.comments.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if model.failedReload {
                        Button("Не удалось загрузить комментарии. Повторить") {
                            Task { await model.reload(model.failedSort) }
                        }
                    } else if model.isLoading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if model.page.comments.isEmpty && model.page.nextToken == nil {
                        Text("Комментариев пока нет").foregroundStyle(YTColor.secondaryText)
                    }
                    let lastID = model.page.comments.last?.id
                    ForEach(model.page.comments) { comment in
                        VStack(alignment: .leading, spacing: 10) {
                            YTCommentRow(comment: comment)
                            repliesBlock(for: comment)
                        }
                        .onAppear {
                            if comment.id == lastID && !model.failedMore { Task { await model.loadMore() } }
                        }
                    }
                    if model.isLoadingMore {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if model.page.nextToken != nil && !model.isLoading {
                        Button(model.failedMore ? "Не удалось загрузить ещё. Повторить" : "Ещё комментарии") {
                            Task { await model.loadMore() }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    @ViewBuilder private func repliesBlock(for comment: AxrTubeCore.Comment) -> some View {
        let id = comment.id
        let loaded = model.replies[id]
        let token = loaded == nil ? model.page.replyTokens[id] : loaded?.nextToken
        if loaded != nil || token != nil {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(loaded?.comments ?? []) { YTCommentRow(comment: $0) }
                if let token {
                    Button {
                        Task { await model.loadReplies(id, token: token) }
                    } label: {
                        HStack(spacing: 6) {
                            if model.loadingReplies.contains(id) { ProgressView().controlSize(.small) }
                            Text(model.failedReplies.contains(id) ? "Не удалось загрузить ответы. Повторить"
                                 : (loaded == nil ? model.page.replyLabels[id] ?? "Ответы" : "Ещё ответы"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(YTColor.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isLoading || model.loadingReplies.contains(id))
                }
            }
            .padding(.leading, 46)
        }
    }
}
#endif
