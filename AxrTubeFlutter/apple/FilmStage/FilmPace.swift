import Foundation

/// Шаг, с которым движок сообщает о месте в файле. У MKV это четверть секунды, у AVI полторы, а после заминки сети
/// VLC копит больший запас, и шаг вырастает до пяти: всё это время картинка идёт, и ждать нечего.
/// Ждём, только когда привычный шаг затянулся.
struct FilmPace {
    /// Пока шаг файла не узнали, терпим дольше.
    private static let unknown: TimeInterval = 4
    private static let least: TimeInterval = 0.8, most: TimeInterval = 9
    private var steps: [TimeInterval] = []

    mutating func note(_ step: TimeInterval) {
        steps.append(min(step, Self.most))
        if steps.count > 4 { steps.removeFirst() }
    }

    /// Дольше стоять на месте — значит, данных не хватает.
    var patience: TimeInterval {
        guard steps.count >= 3 else { return Self.unknown }
        // Смотрим на самый долгий из последних: вырос шаг — терпим дольше сразу, а не после нескольких ложных тревог.
        return min(max((steps.max() ?? 0) * 1.4 + 0.4, Self.least), Self.most)
    }
}
