import Foundation

/// Что пользователь попросил не показывать в лентах. История, плейлисты, поиск
/// и страницы каналов этим правилам не подчиняются: туда заходят за конкретным роликом.
public struct FeedVisibility: Equatable, Sendable {
    public var showMovies: Bool
    public var hideWatched: Bool
    /// Начатые на этом телефоне ролики и досмотрен ли каждый до конца.
    public var completion: [String: Bool]

    public init(settings: AppSettings, completion: [String: Bool] = [:]) {
        (showMovies, hideWatched) = (settings.showMovies, settings.hideWatched)
        self.completion = completion
    }

    public func apply(to videos: [Video]) -> [Video] {
        videos.filter { (showMovies || !$0.isMovie) && !(hideWatched && isWatched($0)) }
    }

    /// Как и на карточке, запись телефона важнее процента от YouTube: ролик,
    /// который начали смотреть заново, снова виден.
    private func isWatched(_ video: Video) -> Bool {
        completion[video.id] ?? ((video.watchProgress ?? 0) >= PlaybackPositionPolicy.completionFraction)
    }
}
