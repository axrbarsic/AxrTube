import Foundation

/// Шаг, с которым движок сообщает о месте в файле. У MKV это четверть секунды, у AVI полторы:
/// всё это время картинка идёт, и ждать нечего. Ждём, только когда привычный шаг затянулся.
struct FilmPace {
    /// Пока шаг файла не узнали, терпим дольше.
    private static let unknown: TimeInterval = 2.5
    private static let least: TimeInterval = 0.8, most: TimeInterval = 3.5
    private var steps: [TimeInterval] = []

    mutating func note(_ step: TimeInterval) {
        guard step < Self.most else { return }
        steps.append(step)
        if steps.count > 7 { steps.removeFirst() }
    }

    /// Дольше стоять на месте — значит, данных не хватает.
    var patience: TimeInterval {
        guard steps.count >= 3 else { return Self.unknown }
        // Середина, а не наибольший: одна заминка привычного шага не меняет.
        let usual = steps.sorted()[steps.count / 2]
        return min(max(usual * 1.6 + 0.3, Self.least), Self.most)
    }
}
