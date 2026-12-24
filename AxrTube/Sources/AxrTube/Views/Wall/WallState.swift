import CoreGraphics
import Foundation

/// Движение «Монолита». Звучащее слово раздувается и теснит соседей, голос расходится от него волной,
/// но строка при этом всегда занимает всю ширину, а экран — всю высоту.
struct WallState {
    /// Слово в этом кадре: его место и насколько оно звучит, уже сказано и подхвачено волной голоса.
    struct Cell: Equatable {
        var place: CGRect
        var spoken: Float = 0, said: Float = 0, wave: Float = 0
    }

    private static let turnTime = 0.75, voiceStep = 1.0 / 60, voiceCount = 48
    /// Столько точек волна голоса проходит за секунду.
    private static let waveSpeed: CGFloat = 900

    private(set) var page = 0
    /// Уходящий экран: он ещё виден, пока новый въезжает на его место.
    private(set) var leaving: Int?
    private(set) var time = 0.0
    private var turned = 1.0, isForward = true
    private var word: Int?
    /// Только слова, которые ещё не успокоились.
    private var spoken: [Int: Float] = [:], said: [Int: Float] = [:]
    private var voice = [Float](repeating: 0, count: voiceCount)
    private var swing: Float = 0, sinceVoice = 0.0
    private var finger: CGPoint?, press: Float = 0

    var isSettled: Bool {
        leaving == nil && finger == nil && press < 0.004 && !voice.contains { abs($0) > 0.004 }
            && said.isEmpty && spoken.allSatisfy { $0.key == word ? $0.value > 0.996 : false }
    }

    /// Раскладка новая: прежние номера слов больше ничего не значат, экран открывается сразу.
    mutating func open(page: Int) { (self, self.page) = (WallState(), page) }

    mutating func touch(_ point: CGPoint?) {
        if let point { finger = point; touched = point } else { finger = nil }
    }
    private var touched = CGPoint.zero

    /// Что звучит сейчас. Новый экран въезжает снизу, при перемотке назад — сверху.
    mutating func say(_ word: Int?, page: Int) {
        if page != self.page {
            (leaving, isForward, turned) = (self.page, page > self.page, 0)
            self.page = page
        }
        guard word != self.word else { return }
        let old = self.word ?? -1, new = word ?? -1
        // Рядом слова гаснут и загораются плавно, далёкая перемотка меняет их сразу.
        if abs(new - old) < 40 {
            for index in min(old, new)..<max(old, new) where index >= 0 { said[index] = said[index] ?? (new > old ? 0 : 1) }
        } else {
            (said, spoken) = ([:], [:])
        }
        self.word = word
        if let word { spoken[word] = spoken[word] ?? 0 }
    }

    mutating func advance(by elapsed: Double, swing: Float) {
        let step = min(max(elapsed, 0), 1.0 / 30)
        time += step
        turned = min(1, turned + step / Self.turnTime)
        if turned >= 1 { leaving = nil }
        press += ((finger == nil ? 0 : 1) - press) * Self.share(step, 0.09)
        for (index, value) in spoken {
            let isNow = index == word, fresh = value + ((isNow ? 1 : 0) - value) * Self.share(step, isNow ? 0.07 : 0.22)
            spoken[index] = !isNow && fresh < 0.004 ? nil : fresh
        }
        for (index, value) in said {
            let goal: Float = index < word ?? 0 ? 1 : 0, fresh = value + (goal - value) * Self.share(step, 0.2)
            said[index] = abs(goal - fresh) < 0.004 ? nil : fresh
        }
        self.swing += (swing - self.swing) * Self.share(step, 0.05)
        sinceVoice += step
        while sinceVoice >= Self.voiceStep {
            sinceVoice -= Self.voiceStep
            voice.removeLast()
            voice.insert(self.swing, at: 0)
        }
    }

    // MARK: Место каждого слова

    /// На сколько строка сдвинута, пока сменяются экраны. Первыми трогаются строки, идущие впереди,
    /// остальные тянутся за ними, поэтому текст растягивается гармошкой и нигде не налезает на себя.
    private func shift(of index: Int, at top: CGFloat, height: CGFloat) -> CGFloat {
        guard leaving != nil else { return 0 }
        let isNew = index == page, place = min(max(top / height, 0), 1)
        let queue = isForward ? (place + (isNew ? 1 : 0)) / 2 : 1 - (place + (isNew ? 0 : 1)) / 2
        let t = min(max((CGFloat(turned) - queue * 0.4) / 0.6, 0), 1), eased = t * t * t * (t * (t * 6 - 15) + 10)
        return (isNew ? 1 - eased : -eased) * height * (isForward ? 1 : -1)
    }

    func cells(_ index: Int, of plan: WallPlan) -> [Cell] {
        let page = plan.pages[index], area = plan.area, rest = Self.rest(page, of: plan)
        let source = word.flatMap { page.words.contains($0) ? rest[$0 - page.words.lowerBound] : nil } ?? CGPoint(x: area.size.width / 2, y: area.size.height / 2)
        var cells = page.words.map { index in
            let spot = rest[index - page.words.lowerBound]
            return Cell(place: .zero, spoken: spoken[index] ?? 0, said: said[index] ?? (index < word ?? 0 ? 1 : 0),
                        wave: wave(at: hypot(spot.x - source.x, spot.y - source.y)))
        }
        let grown = cells.indices.map { index -> CGFloat in
            let gap = hypot(rest[index].x - touched.x, rest[index].y - touched.y) / 70
            let push = CGFloat(cells[index].spoken) * 0.26 + CGFloat(cells[index].wave) * 0.45 + CGFloat(press) * exp(-gap * gap) * 0.4
            return max(1 + push, 0.75)
        }
        // Строка растёт вместе со своим самым крупным словом, остальные уступают ей место.
        let tall = page.rows.map { row -> CGFloat in
            let own = grown[row.words.lowerBound - page.words.lowerBound..<row.words.upperBound - page.words.lowerBound]
            return row.fontSize * (1 + ((own.max() ?? 1) - 1) * 0.55)
        }
        let unit = area.height / max(tall.reduce(0, +), 1)
        var top = WallPlan.Area.edge
        for (number, row) in page.rows.enumerated() {
            let drift = shift(of: index, at: top, height: area.size.height)
            let local = row.words.lowerBound - page.words.lowerBound..<row.words.upperBound - page.words.lowerBound
            let natural = local.reduce(0) { $0 + plan.words[page.words.lowerBound + $1].width * grown[$1] }
            let scale = row.width / (natural + WallPlan.space * CGFloat(local.count - 1))
            var x = WallPlan.Area.side
            for index in local {
                let width = plan.words[page.words.lowerBound + index].width * grown[index] * scale
                cells[index].place = CGRect(x: x, y: top + drift, width: width, height: tall[number] * unit)
                x += width + WallPlan.space * scale
            }
            top += tall[number] * unit
        }
        return cells
    }

    /// Середины слов в покое: по ним волна знает, далеко ли ей бежать.
    private static func rest(_ page: WallPlan.Page, of plan: WallPlan) -> [CGPoint] {
        let unit = plan.area.height / max(page.rows.reduce(0) { $0 + $1.fontSize }, 1)
        var top = WallPlan.Area.edge, spots: [CGPoint] = []
        for row in page.rows {
            var x = WallPlan.Area.side
            for word in plan.words[row.words] {
                spots.append(CGPoint(x: x + word.width * row.fontSize / 2, y: top + row.fontSize * unit / 2))
                x += (word.width + WallPlan.space) * row.fontSize
            }
            top += row.fontSize * unit
        }
        return spots
    }

    private func wave(at distance: CGFloat) -> Float {
        let place = max(Double(distance / Self.waveSpeed) - sinceVoice, 0) / Self.voiceStep, low = Int(place)
        guard low + 1 < voice.count else { return 0 }
        let value = voice[low] + (voice[low + 1] - voice[low]) * Float(place - Double(low))
        return min(max(value * Float(exp(-distance / 420)), -0.4), 0.5)
    }

    private static func share(_ step: Double, _ settle: Double) -> Float { Float(1 - exp(-step / settle)) }
}
