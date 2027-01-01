#if os(iOS)
import Foundation
import QuartzCore
import AxrTubeCore

private let log = AppLog(category: "effects")

/// Считает глубину кадр за кадром, пока комната на экране, и не даёт телефону перегреться.
@MainActor
final class RoomSight {
    enum State: String {
        /// Камеру не разрешили, камеры нет.
        case denied, blind
        /// Нейросети нет: рельеф даёт яркость.
        case flat
        /// Нейросеть готовится к первому запуску; готова; не запустилась.
        case preparing, ready, broken
    }

    /// Чаще не нужно: между картами глубины рельеф переходит плавно.
    private static let rest = 0.05, hotRest = 0.2
    private var depth: RoomDepth?
    private var work: Task<Void, Never>?

    var isRunning: Bool { work != nil }

    func start(model: URL, _ frame: @escaping @MainActor () -> RoomFrame?, tell: @escaping @MainActor (State) -> Void,
               found: @escaping @MainActor ([Float16]) -> Void) {
        guard work == nil else { return }
        work = Task { [weak self] in
            guard let depth = await self?.open(model, tell) else { return }
            var seen = 0, count = 0, spent = 0.0, since = CACurrentMediaTime()
            while !Task.isCancelled {
                guard let now = frame(), now.number != seen else {
                    try? await Task.sleep(for: .milliseconds(8))
                    continue
                }
                seen = now.number
                let began = CACurrentMediaTime(), heat = ProcessInfo.processInfo.thermalState
                do {
                    let near = try await depth.look(now)
                    guard !Task.isCancelled else { return }
                    found(near)
                } catch {
                    log.error("[room] глубина не посчиталась: \(error.localizedDescription)")
                    return tell(.broken)
                }
                let took = CACurrentMediaTime() - began
                (count, spent) = (count + 1, spent + took)
                if count == 100 {
                    let pace = Double(count) / (CACurrentMediaTime() - since)
                    log.notice("[room] глубина \(Int(pace.rounded())) раз в секунду, по \(Int(spent * 10)) мс, нагрев \(heat.rawValue)")
                    (count, spent, since) = (0, 0, CACurrentMediaTime())
                }
                let pause = (heat.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? Self.hotRest : Self.rest) - took
                try? await Task.sleep(for: .seconds(max(pause, 0.004)))
            }
        }
    }

    func stop() {
        work?.cancel()
        work = nil
    }

    private func open(_ model: URL, _ tell: @MainActor (State) -> Void) async -> RoomDepth? {
        if let depth { return depth }
        tell(.preparing)
        let began = CACurrentMediaTime()
        do {
            let fresh = try await RoomDepth(package: model)
            depth = fresh
            log.notice("[room] нейросеть готова за \(Int((CACurrentMediaTime() - began) * 1000)) мс")
            tell(.ready)
            return fresh
        } catch {
            log.error("[room] нейросеть не открылась: \(error.localizedDescription)")
            tell(.broken)
            return nil
        }
    }
}
#endif
