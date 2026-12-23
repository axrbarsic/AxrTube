import AVFoundation

/// Чего `RouteController` просит у плеера. Сам он не знает ни об источниках,
/// ни о кэше, ни об интерфейсе.
@MainActor
protocol RouteHost: AnyObject {
    var selectedVideoID: String? { get }
    /// Ролик выбран и не убран кнопкой «Стоп».
    var hasPlayableSelection: Bool { get }
    var isAirPlaying: Bool { get }
    var prefersAirPlayMixing: Bool { get }

    /// Запускает текущий элемент; false, если пуск сейчас запрещён или отложен.
    func startForRoute(reason: String, sessionIsActive: Bool) -> Bool
    /// true: пользовательский Play выполнен иначе (боевой режим заново ищет источник).
    func takesOverUserPlay() -> Bool
    /// Звук сейчас остановится: сохранить место просмотра.
    func routeWillPause()
    /// Прекратить борьбу с зависанием: остановка намеренная.
    func stopStallWork()
    /// Перечитать экран блокировки после смены маршрута.
    func routeDidSettle()

    /// Элемент пересобран после сбоя звука: вернуть подписки.
    func routeDidReplaceItem(_ item: AVPlayerItem)
    var positionForReinstall: TimeInterval { get }

    // MARK: AirPlay

    /// Приёмник появился, пропал или сменился.
    func reconcileAirPlayRoute()
    /// Запомнить место: после смены приёмника часы плеера могут показать ноль.
    func noteAirPlayTimelineTransition()
    /// Отменить отложенный возврат на источник для телефона.
    func suspendAirPlayLocalReturn()
    func cancelDeferredAirPlayStart()
    /// Пользователь сам нажал Play. `onPhone`: приёмник не выбран.
    func userChosePlay(onPhone: Bool, afterAirPlayLoss: Bool)
    /// Пуск ждёт перемотки на приёмнике; `completion` вызовется, когда она подтверждена.
    func deferResumeUntilSeek(_ item: AVPlayerItem, generation: UInt,
                              completion: @escaping @MainActor (Bool) -> Void) -> Bool
    /// Место, к которому надо вернуться после возобновления на приёмнике.
    func captureResumeAnchor(_ item: AVPlayerItem) -> AirPlayResumeAnchor?
    func verifyResumeAnchor(_ anchor: AirPlayResumeAnchor, item: AVPlayerItem)
}
