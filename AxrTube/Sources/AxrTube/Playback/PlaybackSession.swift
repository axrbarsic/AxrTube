import Foundation
import AxrTubeCore

/// Время жизни одного выбора ролика. Всё, что загружает, ищет источник или
/// ждёт сеть, работает внутри сессии: новый ролик, остановка или повтор
/// завершают её, и её задачи отменяются разом.
///
/// `wait` не может вернуть результат в чужую сессию: если за время ожидания
/// ролик сменился, он бросает `CancellationError`, и дальше код не идёт.
@MainActor
final class PlaybackSession {
    /// Различает сессии в журналах и ключах; сравнивать для проверки не нужно.
    let number: UInt
    private(set) var isActive = true
    private var tasks: [UUID: Task<Void, Never>] = [:]

    init(number: UInt) { self.number = number }

    deinit { for task in tasks.values { task.cancel() } }

    func end() {
        isActive = false
        for task in tasks.values { task.cancel() }
        tasks = [:]
    }

    /// Бросает, если ролик сменился или задачу отменили.
    func check() throws {
        guard isActive, !Task.isCancelled else { throw CancellationError() }
    }

    /// Ждёт результат и отдаёт его только живой сессии. `discard` освобождает
    /// то, что операция успела создать для уже ненужного ролика.
    func wait<T>(_ operation: @MainActor () async throws -> T,
                 discard: @MainActor (T) async -> Void = { _ in }) async throws -> T {
        try check()
        let value: T
        do { value = try await operation() } catch {
            try check()
            throw error
        }
        guard isActive, !Task.isCancelled else {
            await discard(value)
            throw CancellationError()
        }
        return value
    }

    /// Адрес прокси: сессия прокси, открытая для уже ненужного ролика, закрывается.
    func waitForProxy(_ operation: @MainActor () async -> URL?) async throws -> URL? {
        try await wait(operation) { url in
            if let url { await HLSCachingProxy.shared.endSession(matching: url) }
        }
    }

    /// Пауза внутри сессии.
    func sleep(_ duration: Duration) async throws {
        try await Task.sleep(for: duration)
        try check()
    }

    /// Запускает работу, которая не переживёт сессию. `CancellationError`
    /// означает «ролик сменился» и ошибкой не считается.
    @discardableResult
    func run(priority: TaskPriority? = nil, _ work: @escaping @MainActor () async throws -> Void) -> Task<Void, Never> {
        let id = UUID()
        let task = Task(priority: priority) { @MainActor [weak self] in
            defer { self?.tasks[id] = nil }
            guard self?.isActive == true, !Task.isCancelled else { return }
            try? await work()
        }
        if isActive { tasks[id] = task } else { task.cancel() }
        return task
    }
}
