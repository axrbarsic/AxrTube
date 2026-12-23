import Foundation
import Observation

/// Таймер сна: через заданное время останавливает звук.
@MainActor
@Observable
final class SleepTimer {
    static let choices = [15, 30, 45, 60]

    private(set) var minutes: Int?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    func set(_ minutes: Int?, action: @escaping @MainActor () -> Void) {
        waiting?.cancel()
        self.minutes = minutes
        guard let minutes else { return }
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(minutes * 60))) != nil, let self else { return }
            self.minutes = nil
            action()
        }
    }
}
