import AxrTubeCore

private let log = AppLog(category: "Player")

/// Звук должен идти, но молчит: ищется сеть, открывается следующий ролик, говорит сообщение в наушниках.
/// Свёрнутое приложение без звука iPhone усыпляет через несколько секунд, поэтому на это время просим отсрочку.
/// Система даёт около половины минуты; второй раз подряд, пока звук не вернулся, не просим.
@MainActor
final class SilenceHold {
    private let audio: any AudioSystem
    private var id: Int?
    private var isSpent = false

    init(_ audio: any AudioSystem) { self.audio = audio }

    func set(_ isNeeded: Bool, why: @autoclosure () -> String) {
        guard isNeeded else {
            isSpent = false
            return end()
        }
        guard id == nil, !isSpent else { return }
        isSpent = true
        id = audio.beginBackgroundTime { [weak self] in self?.expired() }
        if !audio.appIsActive { log.notice("[hold] свёрнуто, звук молчит: \(why())") }
    }

    private func expired() {
        // Приложение вот-вот уснёт: эта строка объяснит, почему звук не вернулся.
        log.error("[hold] отсрочка кончилась, а звук не вернулся")
        end()
    }

    private func end() {
        guard let id else { return }
        self.id = nil
        audio.endBackgroundTime(id)
    }
}
