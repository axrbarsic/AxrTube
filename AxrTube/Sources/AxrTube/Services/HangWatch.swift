import AxrTubeCore
import Foundation

/// Замечает, что экран перестал отвечать: раз в полсекунды просит главный поток отозваться.
/// Работает, только пока приложение на экране.
final class HangWatch: @unchecked Sendable {
    /// Дольше этого палец уже чувствует заминку.
    static let noticeable = 0.4
    private static let frozen = 3.0

    private let queue = DispatchQueue(label: "axrtube.hang-watch", qos: .utility)
    private let report: @Sendable (_ seconds: Double, _ isOver: Bool) -> Void
    // Меняется только в этой очереди.
    private var timer: DispatchSourceTimer?
    private var askedAt: DispatchTime?
    private var round = 0
    private var saidFrozen = false

    init(report: @escaping @Sendable (Double, Bool) -> Void) { self.report = report }

    func set(isActive: Bool) {
        queue.async { [self] in
            round += 1
            (askedAt, saidFrozen) = (nil, false)
            timer?.cancel()
            timer = nil
            guard isActive else { return }
            let new = DispatchSource.makeTimerSource(queue: queue)
            new.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(100))
            new.setEventHandler { [weak self] in self?.ask() }
            new.resume()
            timer = new
        }
    }

    private func ask() {
        if let askedAt {
            let spent = Self.seconds(since: askedAt)
            if spent > Self.frozen, !saidFrozen { saidFrozen = true; report(spent, false) }
            return
        }
        let began = DispatchTime.now(), asked = round
        askedAt = began
        DispatchQueue.main.async { [self] in
            let spent = Self.seconds(since: began)
            queue.async { [self] in
                guard asked == round else { return }
                (askedAt, saidFrozen) = (nil, false)
                if spent > Self.noticeable { report(spent, true) }
            }
        }
    }

    private static func seconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    }
}
