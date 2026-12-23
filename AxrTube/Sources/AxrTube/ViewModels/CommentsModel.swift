import Foundation
import Observation
import AxrTubeCore

/// Комментарии ролика: порядок, страницы и ответы. Экран только показывает.
@MainActor
@Observable
final class CommentsModel {
    struct ReplyPage {
        var comments: [AxrTubeCore.Comment] = []
        var nextToken: String?
        var seenTokens = Set<String>()
    }

    private(set) var page = CommentsPage.empty
    private(set) var sort: CommentSortOption?
    private(set) var isLoading = true
    private(set) var isLoadingMore = false
    private(set) var failedReload = false
    private(set) var failedSort: CommentSortOption?
    private(set) var failedMore = false
    private(set) var replies: [String: ReplyPage] = [:]
    private(set) var loadingReplies = Set<String>()
    private(set) var failedReplies = Set<String>()
    private var generation = UUID()
    private var seenPageTokens = Set<String>()
    private var videoID = ""
    private var api: InnerTubeAPI?

    func start(videoID: String, api: InnerTubeAPI) async {
        self.videoID = videoID
        self.api = api
        await reload(nil, reset: true)
    }

    /// Экран закрыт: ответы, которые ещё в пути, больше не нужны.
    func stop() { generation = UUID() }

    func reload(_ option: CommentSortOption?, reset: Bool = false) async {
        guard let api else { return }
        let id = UUID()
        generation = id
        if reset {
            page = .empty
            sort = nil
            replies = [:]
            seenPageTokens = []
        }
        let options = page.sortOptions
        isLoading = true
        isLoadingMore = false
        loadingReplies = []
        failedReload = false
        failedSort = nil
        defer { if generation == id { isLoading = false } }
        do {
            var next: CommentsPage
            if let option {
                next = try await api.fetchCommentsPage(continuation: option.token)
            } else {
                next = try await api.fetchCommentsPage(videoId: videoID)
            }
            guard !Task.isCancelled, generation == id else { return }
            if next.sortOptions.isEmpty { next.sortOptions = options }
            var seen = Set<String>()
            next.comments = next.comments.filter { seen.insert($0.id).inserted }
            replies = [:]
            seenPageTokens = option.map { Set([$0.token]) } ?? []
            if let nextToken = next.nextToken, seenPageTokens.contains(nextToken) { next.nextToken = nil }
            failedMore = false
            failedReplies = []
            page = next
            sort = option
        } catch {
            guard !Task.isCancelled, generation == id else { return }
            // Keep the old selected chip and rows until the new page succeeds.
            failedReload = true
            failedSort = option
        }
    }

    func loadMore() async {
        guard let api, let token = page.nextToken, !isLoading, !isLoadingMore else { return }
        let id = generation
        isLoadingMore = true
        failedMore = false
        defer { if generation == id { isLoadingMore = false } }
        do {
            let next = try await api.fetchCommentsPage(continuation: token)
            guard !Task.isCancelled, generation == id, page.nextToken == token else { return }
            var known = Set(page.comments.map(\.id))
            page.comments += next.comments.filter { known.insert($0.id).inserted }
            page.replyTokens.merge(next.replyTokens) { _, newer in newer }
            page.replyLabels.merge(next.replyLabels) { _, newer in newer }
            seenPageTokens.insert(token)
            page.nextToken = next.nextToken.flatMap { seenPageTokens.contains($0) ? nil : $0 }
        } catch {
            guard !Task.isCancelled, generation == id else { return }
            failedMore = true
        }
    }

    func loadReplies(_ id: String, token: String) async {
        guard let api, !isLoading, loadingReplies.insert(id).inserted else { return }
        let request = generation
        failedReplies.remove(id)
        defer { if generation == request { loadingReplies.remove(id) } }
        do {
            let next = try await api.fetchCommentsPage(continuation: token)
            guard !Task.isCancelled, generation == request else { return }
            var loaded = replies[id] ?? ReplyPage()
            var known = Set(loaded.comments.map(\.id))
            loaded.comments += next.comments.filter { known.insert($0.id).inserted }
            loaded.seenTokens.insert(token)
            loaded.nextToken = next.nextToken.flatMap { loaded.seenTokens.contains($0) ? nil : $0 }
            replies[id] = loaded
        } catch {
            guard !Task.isCancelled, generation == request else { return }
            failedReplies.insert(id)
        }
    }
}
