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

    /// `isPicked`: ленту составляет YouTube, а не подписки. Там прячем и фильмы, выложенные обычными
    /// каналами; на канал из подписок человек подписался сам, его ролики остаются.
    public func apply(to videos: [Video], isPicked: Bool = false) -> [Video] {
        videos.filter { video in
            let isMovie = video.isMovie || isPicked && UploadedFilm.matches(video)
            return (showMovies || !isMovie) && !(hideWatched && isWatched(video))
        }
    }

    /// Как и полоска на карточке, решает запись телефона: ролик, который начали смотреть заново, снова виден.
    private func isWatched(_ video: Video) -> Bool { completion[video.id] == true }
}
