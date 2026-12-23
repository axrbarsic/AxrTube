/// Чем закончилась просьба сохранить ролик на телефон.
extension SavedStreamService {
    enum LocalSaveResult: Equatable {
        case ready(audioOnly: Bool), queued(audioOnly: Bool), failed, superseded

        var message: String? {
            switch self {
            case .ready(audioOnly: true): "Звук сохранён и доступен без интернета"
            case .ready(audioOnly: false): "Видео сохранено и доступно без интернета"
            case .queued(audioOnly: true): "Сохранение звука в очереди"
            case .queued(audioOnly: false): "Сохранение видео в очереди"
            case .failed: "Не удалось начать сохранение"
            case .superseded: nil
            }
        }

        var accepted: Bool {
            switch self {
            case .ready, .queued: true
            case .failed, .superseded: false
            }
        }
    }
}
