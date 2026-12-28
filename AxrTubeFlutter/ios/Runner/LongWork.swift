import BackgroundTasks
import UIKit

/// Долгая закачка в свёрнутом приложении. С iOS 26 система разрешает закончить начатое человеком и сама показывает,
/// сколько осталось. Не разрешила — закачка замрёт и продолжится, когда приложение откроют.
@MainActor
final class LongWork {
    /// Имена объявлены в Info.plist: `<приложение>.film.*`.
    private static let family = "\(Bundle.main.bundleIdentifier ?? "").film."
    private static let whole: Int64 = 1000

    private var task: BGContinuedProcessingTask?
    private var name: String?
    private var title = "", detail = "", part = 0.0

    func keep(_ title: String, _ detail: String, _ part: Double) {
        (self.title, self.detail, self.part) = (title, detail, part)
        if task != nil { return tell() }
        // Просить можно, только пока приложение на экране.
        if name == nil, UIApplication.shared.applicationState == .active { ask() }
    }

    func finish() {
        task?.progress.completedUnitCount = Self.whole
        task?.setTaskCompleted(success: true)
        if task == nil, let name { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: name) }
        (task, name) = (nil, nil)
    }

    private func ask() {
        let name = Self.family + UUID().uuidString
        self.name = name
        BGTaskScheduler.shared.register(forTaskWithIdentifier: name, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, let task = task as? BGContinuedProcessingTask, self.name == name else {
                    return task.setTaskCompleted(success: true)
                }
                self.begin(task)
            }
        }
        let request = BGContinuedProcessingTaskRequest(identifier: name, title: title, subtitle: detail)
        request.strategy = .queue
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            NSLog("[work] iOS не разрешила долгую закачку: %@", "\(error)")
        }
    }

    private func begin(_ task: BGContinuedProcessingTask) {
        self.task = task
        task.progress.totalUnitCount = Self.whole
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                // Время вышло или человек нажал «стоп». Имя не освобождаем: снова просить будем со следующей закачкой.
                self?.task?.setTaskCompleted(success: false)
                self?.task = nil
            }
        }
        tell()
    }

    private func tell() {
        guard let task else { return }
        task.progress.completedUnitCount = max(task.progress.completedUnitCount, min(Self.whole - 1, Int64(part * Double(Self.whole))))
        if task.title != title || task.subtitle != detail { task.updateTitle(title, subtitle: detail) }
    }
}
