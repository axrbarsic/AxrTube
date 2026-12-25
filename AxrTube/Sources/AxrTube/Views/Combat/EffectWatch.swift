import Foundation
import AxrTubeCore

private let effectLog = AppLog(category: "Effects")

/// Сторож живой картинки. Окно видно, а первого кадра всё нет — значит, эффект застрял: сторож записывает
/// в журнал, на чём, и сообщает экрану, а тот создаёт окно заново. Пустого места пользователь видеть не должен.
@MainActor
final class EffectWatch {
    private let name: String
    /// Два таких срока подряд на экране без кадра — эффект застрял.
    private let patience: Duration
    private var timer: Task<Void, Never>?
    private var isVisible = false
    private var hasPainted = false

    init(_ name: String, patience: Duration = .milliseconds(1200)) { (self.name, self.patience) = (name, patience) }

    /// Повторный вызов с тем же значением ничего не меняет.
    /// - Parameters:
    ///   - isPlaced: окно на экране и имеет размер; без этого рисовать негде, и ждать кадра рано.
    ///   - state: на чём остановилась подготовка, для журнала.
    func expect(_ isVisible: Bool, isPlaced: @escaping () -> Bool, state: @escaping () -> String, stuck: @escaping () -> Void) {
        guard isVisible != self.isVisible else { return }
        (self.isVisible, hasPainted) = (isVisible, false)
        timer?.cancel()
        guard isVisible else { return }
        timer = Task { [weak self, patience, name] in
            var wasPlaced = false
            while !Task.isCancelled {
                try? await Task.sleep(for: patience)
                guard let self, !Task.isCancelled, !hasPainted else { return }
                // Окно только что появилось: даём ему весь срок.
                let isPlacedNow = isPlaced()
                guard isPlacedNow, wasPlaced else { wasPlaced = isPlacedNow; continue }
                effectLog.error("[effect] \(name): нет первого кадра, \(state())")
                return stuck()
            }
        }
    }

    func painted() {
        guard !hasPainted else { return }
        hasPainted = true
        timer?.cancel()
    }

    func stop() {
        timer?.cancel()
        isVisible = false
    }
}
