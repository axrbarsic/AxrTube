/// Зачем приложение идёт в сеть. Указывается у каждого запроса: без назначения
/// вызов `TrafficSession` не соберётся.
public enum TrafficPurpose: String, CaseIterable, Sendable {
    // Воспроизведение
    /// Вход в аккаунт и обновление его ключей.
    case account
    /// Ответ `/player` и плейлисты со ссылками на дорожки.
    case streamAddress
    case audio
    case video
    /// Отметки SponsorBlock.
    case segments

    // Запросил сам пользователь
    /// Лента, поиск, канал или плейлист, открытые на экране.
    case catalog
    case recommendations
    case comments
    case transcript
    /// Краткое содержание и озвучка стенограммы.
    case summary
    /// Подписка, отметка «нравится», изменение плейлиста.
    case action
    /// Разбор присланной ссылки.
    case link
    /// Отметка о просмотре в истории аккаунта.
    case watchHistory
    /// Звук ролика, который попросили скачать заранее.
    case requestedAudio

    /// Мелкая обложка карточки и значок канала: единицы килобайт, поэтому и в боевом режиме.
    case thumbnail

    // Приложение делает без просьбы
    /// Обложки и кадры в полном размере.
    case artwork
    /// Уточнение дат и заголовков уже показанных роликов.
    case enrichment
    /// Обновление раздела без участия пользователя.
    case refresh
    /// Загрузка того, что ещё не открыто.
    case preload
    /// Сохранение ролика на телефон.
    case download
}
