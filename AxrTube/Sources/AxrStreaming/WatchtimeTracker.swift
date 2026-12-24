import Foundation
import os

private let log = Logger(subsystem: appSubsystem, category: "Watchtime")

/// Запоминает место остановки и сообщает YouTube, какой отрезок ролика просмотрен.
/// Благодаря этому ролик попадает в историю аккаунта с полоской прогресса.
@MainActor
public final class WatchtimeTracker {
    private struct Visit {
        var video = ""
        /// Случайный номер просмотра: по нему YouTube связывает отметки между собой.
        var session = ""
        var addresses: PlaybackTrackingURLs?
        /// Начало ещё не отправленного отрезка. `nil`, пока не отправлена первая отметка.
        var from: TimeInterval?
    }

    private let api: InnerTubeAPI
    private let states: VideoStateStore
    private var visit = Visit()

    public init(api: InnerTubeAPI, states: VideoStateStore = .shared) {
        (self.api, self.states) = (api, states)
    }

    /// Начать учёт нового ролика. Возвращает работу, которая досылает отметку о прежнем.
    /// Если `position` не задана, прежний ролик не отмечается.
    public func begin(_ video: String, session: String, leavingAt position: TimeInterval? = nil,
                      of duration: TimeInterval = 0) -> @Sendable () async -> Void {
        let (old, api, states) = (visit, api, states)
        visit = Visit(video: video, session: session)
        guard let position, duration > 0, !old.video.isEmpty else { return {} }
        return {
            if old.from == nil {
                await api.reportPlaybackStarted(videoId: old.video, cpn: old.session, trackingURLs: old.addresses)
            }
            // Ролик могли закрыть, не дождавшись звука: ноль не должен стереть прежнюю отметку.
            await states.savePassiveCheckpoint(videoId: old.video, position: position, duration: duration)
            await Self.report(old, from: old.from ?? 0, to: position, api: api)
        }
    }

    /// Адреса отметок приходят позже самого ролика.
    public func setTrackingURLs(_ addresses: PlaybackTrackingURLs?) {
        visit.addresses = addresses
    }

    /// Пауза, сворачивание или закрытие плеера.
    public func checkpoint(position: TimeInterval, duration: TimeInterval) async {
        let current = visit
        guard !current.video.isEmpty, duration > 0 else { return }
        // Отрезок считается от нуля: отрезок нулевой длины YouTube отбрасывает вместе с местом остановки.
        let from = current.from ?? 0
        // Сдвигаем до отправки: пока она идёт, может начаться другой ролик.
        visit.from = position
        if current.from == nil {
            await api.reportPlaybackStarted(videoId: current.video, cpn: current.session, trackingURLs: current.addresses)
        }
        await states.savePassiveCheckpoint(videoId: current.video, position: position, duration: duration)
        await Self.report(current, from: from, to: position, api: api)
    }

    private nonisolated static func report(_ visit: Visit, from: TimeInterval, to: TimeInterval, api: InnerTubeAPI) async {
        // После перемотки назад отрезок вышел бы вывернутым.
        guard to >= from else { return }
        log.notice("\(visit.video, privacy: .public): просмотрено \(Int(from))–\(Int(to)) с")
        await api.reportWatchtime(videoId: visit.video, cpn: visit.session, trackingURLs: visit.addresses,
                                  segmentStart: from, segmentEnd: to)
    }
}
