import Foundation

/// Частота всех живых эффектов: 120 кадров в секунду, без исключений. Ниже её опускает только сам iPhone,
/// например в режиме энергосбережения. Если кадры не успевают, падает чёткость, а не частота.
enum EffectFrames {
    static let perSecond = 120
    /// Доля кадров экрана, ниже которой ясно, что телефон не успевает рисовать.
    static let enough = 0.88
}

/// Считает, сколько кадров вышло на самом деле.
struct FrameMeter {
    private static let window = 3.0

    private var frames = 0
    private var began: Double?
    private var slowWindows = 0

    /// Рисование остановили: простой не должен считаться медленной работой.
    mutating func pause() { (frames, began, slowWindows) = (0, nil, 0) }

    /// Раз в три секунды отдаёт число кадров в секунду.
    /// - Parameter granted: сколько кадров даёт сам экран. Если он замедлился, эффект не виноват.
    mutating func tick(at now: Double, granted: Int = EffectFrames.perSecond) -> Int? {
        guard let began else { self.began = now; return nil }
        frames += 1
        let passed = now - began
        guard passed >= Self.window else { return nil }
        let rate = Int((Double(frames) / passed).rounded())
        slowWindows = Double(rate) < Double(granted) * EffectFrames.enough ? slowWindows + 1 : 0
        (frames, self.began) = (0, now)
        return rate
    }

    /// Не успевает уже второй раз подряд: один сбой ещё ничего не значит.
    var isSlow: Bool { slowWindows >= 2 }
}
