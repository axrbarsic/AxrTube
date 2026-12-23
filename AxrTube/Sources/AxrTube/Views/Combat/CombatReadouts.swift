#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Две цифры и одна фраза: как быстро качается, сколько потрачено и на сколько хватит без сети.
struct CombatReadouts: View {
    let vm: PlaybackViewModel
    @State private var isQuiet = false

    var body: some View {
        // Счётчик опрашивается прямо во время скачивания, поэтому цифры меняются сразу.
        // Чаще их не прочесть, а кривая рядом едет на полной частоте экрана.
        TimelineView(.animation(minimumInterval: isQuiet ? 0.2 : 1 / 15)) { moment in
            let traffic = TrafficMeter.shared.snapshot
            let speed = traffic.speed(at: moment.date)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    card("Скорость", TrafficFormatter.speed(speed)) {
                        SpeedCurve(isQuiet: isQuiet)
                    }
                    card("Потрачено на ролик", TrafficFormatter.kilobytes(traffic.video)) {
                        HStack(spacing: 6) {
                            Circle().fill(speed > 0 ? YTColor.accent : YTColor.divider).frame(width: 9, height: 9)
                            Text(speed > 0 ? "Качается" : "Сейчас не качает")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(YTColor.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                }
                Text(supply)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: traffic.isQuiet(at: moment.date), initial: true) { _, quiet in isQuiet = quiet }
        }
        .monospacedDigit()
        .allowsHitTesting(false)
    }

    private var supply: String {
        if vm.isFullyCached { return "Ролик скачан целиком, сеть не нужна" }
        guard vm.currentItemIsProxied else { return vm.isLoading ? "Подключаюсь…" : "Поток идёт напрямую, без запаса" }
        let supply = CombatSupply(ranges: vm.cachedTimeRanges, time: vm.shownTime, duration: vm.duration, isComplete: false)
        return supply.ahead < 1 ? "Запаса пока нет" : "Без сети доиграет ещё \(formatDuration(supply.ahead))"
    }

    private func card(_ title: String, _ value: String, @ViewBuilder detail: () -> some View) -> some View {
        let cut = value.lastIndex(of: " ") ?? value.endIndex
        return VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(YTColor.secondaryText)
            (Text(value[..<cut]).font(.system(size: 36, weight: .bold, design: .rounded))
                + Text(value[cut...]).font(.system(size: 18, weight: .semibold, design: .rounded)))
                .foregroundStyle(YTColor.accent)
                .minimumScaleFactor(0.6)
            detail().frame(height: 22)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(YTColor.chip, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// Скорость за последние полминуты.
private struct SpeedCurve: View {
    let isQuiet: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / Double(EffectFrames.perSecond), paused: isQuiet)) { moment in
            curve(TrafficMeter.shared.snapshot.curve(at: moment.date, seconds: 30, points: 90))
        }
        .accessibilityHidden(true)
    }

    private func curve(_ values: [Double]) -> some View {
        let ink = YTColor.accent
        let top = TrafficFormatter.scaleTop(values.max() ?? 0)
        return Canvas { context, size in
            guard values.count > 1 else { return }
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                                    y: 1 + (size.height - 2) * (1 - value / top))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(ink.opacity(0.22)))
            context.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
    }
}
#endif
