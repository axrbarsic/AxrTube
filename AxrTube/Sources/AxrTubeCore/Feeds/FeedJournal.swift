import Foundation

/// Чем закончилась загрузка ленты и что при этом видел пользователь. Пустой экран — ошибка.
enum FeedJournal {
    private static let log = AppLog(category: "Feed")

    static func note(_ name: String, since began: Date, _ answer: Result<Int, any Error>, onScreen: Int) {
        let time = (-began.timeIntervalSinceNow).formatted(.number.precision(.fractionLength(1)))
        switch answer {
        case .success(let count): log.notice("[feed] \(name): \(count) роликов за \(time) с")
        case .failure(let error):
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            let problem = error as NSError, text = "[feed] \(name): \(problem.domain) \(problem.code) через \(time) с, на экране "
            if onScreen > 0 { log.notice(text + "\(onScreen) сохранённых") } else { log.error(text + "пусто") }
        }
    }
}
