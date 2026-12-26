import Testing
@testable import AxrModels
@testable import AxrYouTube

struct FeedVisibilityTests {
    private func shown(_ videos: [Video], completion: [String: Bool] = [:], _ change: (inout AppSettings) -> Void = { _ in }) -> [String] {
        var settings = AppSettings()
        change(&settings)
        return FeedVisibility(settings: settings, completion: completion).apply(to: videos).map(\.id)
    }

    @Test func moviesAreHiddenUntilAsked() {
        var movie = Video(id: "movie", title: "Фильм", channelTitle: "Студия", duration: 7_200)
        movie.isMovie = true
        let long = Video(id: "long", title: "Длинный ролик", channelTitle: "Канал", duration: 9_000)
        #expect(shown([movie, long]) == ["long"])
        #expect(shown([movie, long]) { $0.showMovies = true } == ["movie", "long"])
    }

    /// Целые фильмы от обычных каналов YouTube никак не помечает.
    @Test(arguments: [
        ("Movie Lab", "КИЛЛИАН МЁРФИ В ЛЕДЕНЯЩЕМ КРОВЬ ТРИЛЛЕРЕ! Побег", 86, true),
        ("Грань закона", "Батлер и Фокс в топовом боевике", 108, true),
        ("Кинотеатр", "Каменный ручей", 95, true),
        ("Канал", "ФИЛЬМ ПРО ОГРАБЛЕНИЕ БАНКА В ИСТОРИИ | Триллер", 87, true),
        ("Movie Lab", "Трейлер: триллер года", 3, false),
        ("TERRA CORE", "Австралия | Документальный фильм | 4K", 66, false),
        ("Школа", "История кино. Занятие №1", 150, false),
        ("Канал", "Подкаст: лучшие триллеры года", 120, false),
        ("Популярная политика", "Закрытый эфир. Декабрь", 82, false),
        ("Канал", "Чернобыль, самая полная версия", 564, false),
    ])
    func uploadedFilms(channel: String, title: String, minutes: Double, isFilm: Bool) {
        let video = Video(id: "v", title: title, channelTitle: channel, duration: minutes * 60)
        func isShown(isPicked: Bool, showMovies: Bool = false) -> Bool {
            var settings = AppSettings()
            settings.showMovies = showMovies
            return !FeedVisibility(settings: settings).apply(to: [video], isPicked: isPicked).isEmpty
        }
        #expect(isShown(isPicked: true) == !isFilm)
        #expect(isShown(isPicked: false) && isShown(isPicked: true, showMovies: true))
    }

    @Test func watchedStayUntilAsked() {
        let videos = [("new", nil), ("half", 0.5), ("elsewhere", 1.0), ("phone", nil), ("again", 1.0)].map {
            Video(id: $0.0, title: $0.0, channelTitle: "Канал", watchProgress: $0.1)
        }
        // «elsewhere» отметил просмотренным YouTube, на телефоне его не открывали. «again» начат заново.
        let completion = ["phone": true, "again": false]
        #expect(shown(videos, completion: completion).count == 5)
        #expect(shown(videos, completion: completion) { $0.hideWatched = true } == ["new", "half", "elsewhere", "again"])
    }

    @Test func storeKnowsWhatIsFinished() async {
        let store = VideoStateStore(suiteName: "completion-tests")
        await store.save(videoId: "done", position: 600, duration: 600)
        await store.save(videoId: "started", position: 60, duration: 600)
        #expect(await store.all().mapValues(\.isCompleted) == ["done": true, "started": false])
        await store.clear(videoId: "done")
        await store.clear(videoId: "started")
    }
}
