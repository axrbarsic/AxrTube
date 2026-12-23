import Foundation

/// Одна фигура роя. Порядок и размеры полей те же, что у `Figure` в `SwarmShapes`.
struct SwarmFigure: Equatable {
    enum Kind: Int32, CaseIterable {
        case bloom, knot, urchin, mandala, galaxy, helix, crystal, loops, flower, heart, butterfly, star, comets, tornado, rings
        case tesseract, lattice, gyroid, braid, globe
        case nebula, mass, sheets, streams, grid, dust, tunnel

        /// Фигуры «Роя».
        static let flowing = Array(allCases.prefix(15))
        /// Фигуры «Импульса»: только то, что объёмно с любой стороны.
        static let solid: [Kind] = [.tesseract, .lattice, .gyroid, .braid, .globe, .crystal, .knot, .urchin, .star, .bloom, .loops, .helix]

        /// Формы во весь экран.
        static let space: [Kind] = [.nebula, .mass, .sheets, .streams, .grid, .dust, .tunnel]
        var fillsScreen: Bool { Self.space.contains(self) }

        /// Хороша вторым голосом: обнимает главную фигуру, а не спорит с ней.
        static let companions: [Kind] = [.mandala, .galaxy, .loops, .comets, .rings]
        /// Помещаются на экран только в одиночку.
        var isWide: Bool { self == .helix || self == .galaxy || self == .comets }
        /// У них есть верх и низ: узнать их можно только прямо.
        var isUpright: Bool { self == .heart || self == .butterfly || self == .tornado || self == .helix }
    }

    var kind: Int32 = 0
    /// Сколько лепестков, витков или лучей.
    var folds: Int32 = 5
    /// Сколько одинаковых фигур стоит в ряд; соседние отражены, как в калейдоскопе.
    var copies: Int32 = 1
    /// Второе целое число: у каждой фигуры своё значение.
    var turns: Int32 = 3
    var a = SIMD4<Float>.zero, b = SIMD4<Float>.zero, c = SIMD4<Float>.zero
    var gap: Float = 1.6, size: Float = 1, seed: Float = 0, pace: Float = 1

    /// Случайная фигура: вид, симметрия и ещё шестнадцать дробных чисел.
    static func random(_ kinds: [Kind], alone: Bool = false, using luck: inout some RandomNumberGenerator) -> Self {
        func four(_ luck: inout some RandomNumberGenerator) -> SIMD4<Float> {
            SIMD4(.random(in: 0..<1, using: &luck), .random(in: 0..<1, using: &luck), .random(in: 0..<1, using: &luck), .random(in: 0..<1, using: &luck))
        }
        var figure = SwarmFigure()
        let kind = kinds.randomElement(using: &luck) ?? .bloom
        figure.kind = kind.rawValue
        figure.folds = .random(in: 3...9, using: &luck)
        figure.turns = .random(in: 2...7, using: &luck)
        (figure.a, figure.b, figure.c) = (four(&luck), four(&luck), four(&luck))
        figure.copies = alone || kind.isWide || kind.fillsScreen ? 1 : [1, 1, 1, 2, 3, 3, 5].randomElement(using: &luck) ?? 1
        let room: Float = figure.copies == 1 ? 1 : figure.copies == 2 ? 0.86 : figure.copies == 3 ? 0.74 : 0.52
        if kind.fillsScreen { (figure.size, figure.gap) = (.random(in: 0.92...1.12, using: &luck), 0) } else { figure.size = room * .random(in: 0.88...1.18, using: &luck) }
        figure.gap = figure.size * .random(in: 1.75...2.1, using: &luck)
        figure.seed = .random(in: 0..<100, using: &luck)
        figure.pace = .random(in: 0.5...1.5, using: &luck) * (Bool.random(using: &luck) ? 1 : -1)
        return figure
    }

    /// Новые числа у той же фигуры. Место, размер и ход времени прежние, поэтому она не прыгает.
    mutating func reshape(using luck: inout some RandomNumberGenerator) {
        let fresh = Self.random([Kind(rawValue: kind) ?? .bloom], using: &luck)
        (folds, turns, a, b, c) = (fresh.folds, fresh.turns, fresh.a, fresh.b, fresh.c)
    }
}

/// Одно выступление роя: главная фигура, спутница и то, как частицы перелетают из прежних фигур в новые.
struct SwarmAct: Equatable {
    static let styles: Int32 = 6

    var main = SwarmFigure(), side = SwarmFigure()
    /// Какая доля частиц рисует спутницу.
    var share: Float = 0
    /// За сколько секунд снимаются с места все частицы и насколько это идёт по порядку, а не вразнобой.
    var spread: Float = 0.8, order: Float = 0.5
    /// Пружина, которая тянет частицу на место, и её трение: чем оно меньше, тем дольше фигура колышется.
    var stiffness: Float = 24, damping: Float = 0.6
    /// Как сильно полосы звука раздувают фигуру.
    var swell: Float = 0.4
    var style: Int32 = 0
    var length = 6.0

    static func random(avoiding recent: [Int32], calm: Bool, temper: SwarmTemper = .flow, using luck: inout some RandomNumberGenerator) -> Self {
        var act = SwarmAct()
        let fresh = temper.kinds.filter { !recent.contains($0.rawValue) }
        act.main = .random(fresh.isEmpty ? temper.kinds : fresh, using: &luck)
        act.side = .random(temper.companions.filter { $0.rawValue != act.main.kind }, alone: true, using: &luck)
        act.main.size *= temper.main
        act.main.gap *= temper.main
        act.side.size *= temper.side
        act.share = Float.random(in: 0..<1, using: &luck) < temper.pairs ? .random(in: temper.share, using: &luck) : 0.05
        act.spread = .random(in: temper.spread, using: &luck)
        act.order = .random(in: 0...1, using: &luck)
        act.stiffness = .random(in: temper.stiffness, using: &luck) * (calm ? 0.4 : 1)
        act.damping = calm ? 1 : .random(in: temper.damping, using: &luck)
        act.swell = .random(in: temper.swell, using: &luck) * (calm ? 0.4 : 1)
        act.style = .random(in: 0..<styles, using: &luck)
        act.length = .random(in: temper.length, using: &luck) * (calm ? 2 : 1)
        return act
    }
}
