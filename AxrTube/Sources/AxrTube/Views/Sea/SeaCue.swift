import Foundation
import AxrTubeCore

/// Что стоит над морем в эту секунду: целая фраза или ничего, если прежняя уже рассыпалась.
struct SeaCue: Equatable {
    var line: Int?
    var word: Int?

    /// За столько секунд до первого слова искры начинают слетаться.
    static let lead = 0.72
    /// Фраза успевает рассыпаться за столько до начала следующей.
    private static let breath = 0.5

    static func at(_ time: TimeInterval, in lines: [SpokenLine]) -> SeaCue {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if rise(middle, lines) <= time { low = middle + 1 } else { high = middle }
        }
        let index = low - 1
        guard lines.indices.contains(index), time < fall(index, lines) else { return SeaCue() }
        return SeaCue(line: index, word: lines[index].word(at: time))
    }

    /// Новая фраза собирается, только когда прежнюю отпустили.
    static func rise(_ index: Int, _ lines: [SpokenLine]) -> TimeInterval {
        let start = lines[index].start - lead
        return index > 0 ? max(start, fall(index - 1, lines) + 0.06) : start
    }

    /// Последнее слово договорили. В быстрой речи ему остаётся хотя бы половина времени до следующей фразы.
    static func fall(_ index: Int, _ lines: [SpokenLine]) -> TimeInterval {
        guard let last = lines[index].words.last else { return lines[index].start }
        let spoken = last.start + min(0.35 + 0.06 * Double(last.text.count), 1.0)
        guard lines.indices.contains(index + 1) else { return spoken }
        let next = lines[index + 1].start
        return min(spoken, max(next - breath, last.start + max(next - last.start, 0) * 0.5))
    }
}
