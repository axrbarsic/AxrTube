import AxrTubeCore
import Observation

/// Отметка «Нравится» у играющего ролика. Меняется сразу, а при отказе YouTube возвращается.
@MainActor
@Observable
final class VideoRating {
    private(set) var status = LikeStatus.none
    @ObservationIgnored private var video = ""
    @ObservationIgnored private var taps = 0
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private let send: @Sendable (LikeStatus, String) async throws -> Void

    init(send: @escaping @Sendable (LikeStatus, String) async throws -> Void) { self.send = send }

    convenience init(api: InnerTubeAPI) {
        self.init { status, video in
            switch status {
            case .like: try await api.like(videoId: video)
            case .dislike: try await api.dislike(videoId: video)
            case .none: try await api.removeLike(videoId: video)
            }
        }
    }

    /// Отметка прежнего ролика не должна оставаться на экране.
    func reset(for video: String) {
        guard self.video != video else { return }
        (self.video, status, taps) = (video, .none, 0)
    }

    /// Ответ YouTube мог опоздать: собственное нажатие важнее.
    func show(_ known: LikeStatus, for video: String) {
        if self.video == video, taps == 0 { status = known }
    }

    /// Повторное нажатие снимает отметку. Запросы уходят по очереди, чтобы последний был последним.
    func toggle(_ wanted: LikeStatus, onFailure: @escaping @MainActor () -> Void) {
        guard !video.isEmpty else { return }
        let old = status
        let new = old == wanted ? .none : wanted
        status = new
        taps += 1
        let (tap, video, previous) = (taps, video, sending)
        sending = Task { [send] in
            await previous?.value
            do { try await send(new, video) } catch {
                guard self.video == video, taps == tap else { return }
                status = old
                onFailure()
            }
        }
    }
}
