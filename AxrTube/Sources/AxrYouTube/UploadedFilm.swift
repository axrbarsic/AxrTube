import Foundation

/// Целый фильм, который выложил обычный канал. Для YouTube это простой ролик без ценника
/// и рейтинга, поэтому узнаём его по длине и словам в заголовке и названии канала.
/// Подкасты, лекции, эфиры, документальные фильмы и разговоры о кино сюда не относятся.
enum UploadedFilm {
    private static let shortest: TimeInterval = 3_600

    /// Жанр в заголовке длинного ролика говорит сам за себя.
    private static let genres = [
        "триллер", "боевик", "мелодрам", "детектив", "комеди", "драма", "драмы", "фэнтези", "вестерн", "ужасы", "ужастик", "thriller",
    ]
    /// Эти слова бывают и в рассказах о кино.
    private static let cinema = ["фильм", "кино", "сериал", "movie", "film"]
    private static let aboutCinema = ["истори", "заняти", "почему"]
    private static let others = [
        "документал", "documentar", "подкаст", "podcast", "интервью", "interview", "обзор", "разбор", "рецензи", "реакци", "пересказ",
        "лекци", "lecture", "аудио", "audiobook", "концерт", "concert", "саундтрек", "soundtrack", "эфир", "стрим", "stream", "новост",
        "кинокритик",
    ]

    static func matches(_ video: Video) -> Bool {
        guard let duration = video.duration, duration >= shortest, !video.isLive, !video.isUpcoming else { return false }
        let title = words(video.title), channel = words(video.channelTitle), all = title + channel
        guard !has(all, others) else { return false }
        return has(title, genres) || has(all, cinema + genres) && !has(title, aboutCinema)
    }

    private static func words(_ text: String) -> [Substring] {
        text.lowercased().replacing("ё", with: "е").split { !$0.isLetter }
    }

    private static func has(_ words: [Substring], _ beginnings: [String]) -> Bool {
        words.contains { word in beginnings.contains { word.hasPrefix($0) } }
    }
}
