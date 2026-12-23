import CoreGraphics
import Foundation

/// Что происходит с полотном: голос, палец, прокрутка и плашка звучащего слова.
/// Саму резину двигает видеочип.
struct SheetState {
    /// Столько последних мгновений громкости помнит полотно: волна доходит до дальнего угла.
    static let voiceCount = 64
    private static let voiceStep = 1.0 / 60

    /// Палец держит полотно: где схватил, где он сейчас и как быстро движется.
    struct Pull: Equatable {
        var from: SIMD2<Float>, to: SIMD2<Float>
        var speed = SIMD2<Float>()
    }

    /// Насколько голос громче или тише обычного, от свежего к старому.
    private(set) var voice = [Float](repeating: 0, count: voiceCount)
    private(set) var pull: Pull?
    private(set) var scroll: Float = 0
    /// Ускорение прокрутки: полотно отстаёт от неё и догоняет.
    private(set) var drag: Float = 0
    /// Плашка звучащего слова в координатах куска стенограммы.
    private(set) var plate = CGRect.zero
    /// Горит ли плашка: до первого слова её нет.
    private(set) var glow: Float = 0
    /// Толчок изнутри в тот кадр, когда зазвучало новое слово.
    private(set) var knock: Float = 0
    private(set) var time = 0.0
    private(set) var step = 0.0
    private var scrollSpeed: Float = 0
    private var goal: CGRect?
    /// Насколько строка уже ушла к следующей: ковёр едет вместе со словами, а не рывками по строкам.
    private var lead: Float = 0
    private var isSpoken = true
    private var sinceVoice = 0.0
    /// Сколько ещё полотно качается после пальца или прыжка.
    private var restless = 0.0

    var isSettled: Bool { pull == nil && restless <= 0 }

    // MARK: Палец

    mutating func touch(_ point: CGPoint) {
        let spot = SIMD2(Float(point.x), Float(point.y))
        pull = Pull(from: spot, to: spot)
    }

    mutating func move(to point: CGPoint) { pull?.to = SIMD2(Float(point.x), Float(point.y)) }

    mutating func release() {
        guard pull != nil else { return }
        pull = nil
        stir()
    }

    // MARK: Слово

    /// Плашка переходит на новое слово, а оно толкает полотно тем сильнее, чем громче голос.
    /// - Parameter rest: где от верха полотна держится звучащая строка.
    mutating func say(_ place: CGRect, level: Float, lead: CGFloat = 0, isSpoken: Bool = true, rest: CGFloat) {
        (self.isSpoken, self.lead) = (isSpoken, Float(lead))
        guard goal != place else { return }
        if abs(Self.scroll(to: place, rest: rest) - scroll) > Float(rest) * 2.8 { return jump(to: place, rest: rest) }
        let sameRow = goal.map { abs($0.minY - place.minY) < 1 } ?? false
        if !sameRow { plate = place }
        goal = place
        knock = 40 + 260 * level
        stir()
    }

    /// Кусок стенограммы набран заново: то же слово теперь лежит в другом месте.
    mutating func shift(by distance: CGFloat) {
        scroll += Float(distance)
        plate.origin.y += distance
        goal?.origin.y += distance
    }

    /// Прыжок к далёкому месту: ехать до него через весь текст незачем.
    mutating func jump(to place: CGRect, rest: CGFloat) {
        (goal, plate) = (place, place)
        scroll = Self.scroll(to: place, rest: rest) - 60
        (scrollSpeed, knock) = (0, 300)
        stir()
    }

    private mutating func stir() { restless = 2.5 }

    private static func scroll(to place: CGRect, rest: CGFloat) -> Float { Float(place.midY - rest) }

    // MARK: Кадр

    mutating func advance(by elapsed: Double, swing: Float, rest: CGFloat) {
        step = min(max(elapsed, 0), 1.0 / 30)
        time += step
        restless = max(0, restless - step)
        hear(swing)
        let dt = Float(step)
        glow += ((isSpoken && goal != nil ? 1 : 0) - glow) * Float(1 - exp(-step / 0.12))
        if let goal {
            // Чуть недодавленная пружина: строки проезжают место и возвращаются.
            drag = (Self.scroll(to: goal, rest: rest) - lead - scroll) * 34 - scrollSpeed * 7.5
            scrollSpeed += drag * dt
            scroll += scrollSpeed * dt
            let share = CGFloat(1 - exp(-step / 0.045))
            plate.origin.x += (goal.minX - plate.minX) * share
            plate.origin.y += (goal.minY - plate.minY) * share
            plate.size.width += (goal.width - plate.width) * share
            plate.size.height = goal.height
        }
        if var held = pull {
            let moved = dt > 0 ? (held.to - lastTouch(held)) / dt : .zero
            held.speed += (moved - held.speed) * Float(1 - exp(-step / 0.039))
            pull = held
            previousTouch = held.to
        } else {
            previousTouch = nil
        }
    }

    /// Толчок уже передан полотну.
    mutating func spendKnock() { knock = 0 }

    private var previousTouch: SIMD2<Float>?
    private func lastTouch(_ held: Pull) -> SIMD2<Float> { previousTouch ?? held.from }

    private mutating func hear(_ swing: Float) {
        sinceVoice += step
        while sinceVoice >= Self.voiceStep {
            sinceVoice -= Self.voiceStep
            voice.removeLast()
            voice.insert(swing, at: 0)
        }
        voice[0] = swing
    }
}
