import AVFoundation
import AxrTubeCore

/// Строка окна «Статистика для сисадминов».
public struct PlaybackStat: Identifiable, Equatable, Sendable {
    public let id: String
    public let value: String
}

extension PlaybackViewModel {
    public func toggleStatsForNerds() {
        statsForNerdsVisible.toggle()
        if statsForNerdsVisible { updateStats() }
    }

    func updateStats() {
        guard let item = player.currentItem else {
            stats = []
            return
        }
        let events = item.accessLog()?.events ?? []
        // Размер берётся у самой картинки: выбранное качество могло ещё не включиться.
        let picture = item.presentationSize
        var rows: [(String, String?)] = [
            ("Ролик", currentVideo?.id),
            ("Картинка", picture.width > 0 ? "\(Int(picture.width))×\(Int(picture.height))" : nil),
            ("Выбрано", qualityLabel ?? "Авто"),
            ("Кодек", selectedFormat.map { Self.codec(in: $0.mimeType) }),
            ("Битрейт потока", events.last.flatMap { Self.speed($0.indicatedBitrate) }),
            ("Скорость сети", events.last.flatMap { Self.speed($0.observedBitrate) }),
            ("Потеряно кадров", "\(events.reduce(0) { $0 + max(0, $1.numberOfDroppedVideoFrames) })"),
            ("Остановок", "\(events.reduce(0) { $0 + max(0, $1.numberOfStalls) })"),
        ]
        rows += [
            ("Старт", startup.ready.map(Self.seconds)),
            ("Полное качество", startup.fullQuality.map(Self.seconds)),
            ("Источник", startup.source),
            ("Заготовлено", startup.prepared),
            ("Сервер", startup.address?.host),
        ]
        stats = rows.map { PlaybackStat(id: $0, value: $1.flatMap { $0.isEmpty ? nil : $0 } ?? "—") }
    }

    /// `video/mp4; codecs="avc1.640028"` → `avc1`.
    static func codec(in mimeType: String) -> String {
        guard let name = mimeType.split(separator: "codecs=\"").dropFirst().first?
            .prefix(while: { $0 != "." && $0 != "," && $0 != "\"" }) else {
            return String(mimeType.prefix { $0 != ";" })
        }
        return String(name)
    }

    static func speed(_ bitsPerSecond: Double) -> String? {
        guard bitsPerSecond.isFinite, bitsPerSecond > 0 else { return nil }
        return bitsPerSecond >= 1_000_000
            ? "\((bitsPerSecond / 1_000_000).formatted(.number.precision(.fractionLength(1)))) Мбит/с"
            : "\(Int(bitsPerSecond / 1000)) кбит/с"
    }

    private static func seconds(_ time: Duration) -> String {
        "\((time / .seconds(1)).formatted(.number.precision(.fractionLength(2)))) с"
    }
}
