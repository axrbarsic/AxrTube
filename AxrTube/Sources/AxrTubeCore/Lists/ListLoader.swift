import Foundation
import Observation

/// Одна загрузка списка за раз. Новая отменяет прежнюю, и опоздавший ответ уже ничего
/// не меняет: работа обязана проверять отмену после каждого ожидания.
@MainActor @Observable
final class ListLoader {
    enum Stage { case first, more }

    private(set) var stage: Stage?
    private(set) var failure: (any Error)?
    @ObservationIgnored private var task: Task<Void, Never>?

    @discardableResult
    func start(_ stage: Stage, _ work: @escaping @MainActor () async throws -> Void) -> Task<Void, Never> {
        stop()
        self.stage = stage
        let task = Task {
            do {
                try await work()
            } catch where !Task.isCancelled {
                failure = error
            } catch {}
            if !Task.isCancelled { self.stage = nil }
        }
        self.task = task
        return task
    }

    func stop() {
        task?.cancel()
        (task, stage, failure) = (nil, nil, nil)
    }

    /// Список показать можно, но пришло не всё.
    func report(_ problem: any Error) { failure = problem }
}

/// Ограничивает запрос по времени: зависший сервер не должен держать экран пустым.
package func within<Value: Sendable>(
    _ limit: Duration, _ work: @escaping @Sendable () async throws -> Value
) async throws -> Value {
    try await withThrowingTaskGroup(of: Value.self) { race in
        defer { race.cancelAll() }
        race.addTask(operation: work)
        race.addTask {
            try await Task.sleep(for: limit)
            throw URLError(.timedOut)
        }
        guard let first = try await race.next() else { throw CancellationError() }
        return first
    }
}
