import Foundation

/// Пакеты AAC из сегмента mp4 (`moof` + `mdat`). Так приходит звук, когда YouTube
/// отвечает 404 на HLS и дорожка собрана из прямого файла.
struct FragmentedAAC {
    static let framesPerPacket = 1024.0

    let packets: [Data]
    let sampleRate: Double
    let channels: UInt32

    /// `nil`, если это не mp4 или запись повреждена.
    init?(_ segment: Data, duration: Double) {
        let bytes = [UInt8](segment)
        var sizes: [Int] = [], packets: [Data] = []
        for box in Self.boxes(bytes, 0..<bytes.count) {
            switch box.type {
            case "moof":
                sizes = Self.boxes(bytes, box.body).filter { $0.type == "traf" }.flatMap { Self.sampleSizes(bytes, $0.body) }
            case "mdat":
                var at = box.body.lowerBound
                for size in sizes {
                    guard size > 0, at + size <= box.body.upperBound else { return nil }
                    packets.append(Data(bytes[at..<(at + size)]))
                    at += size
                }
                sizes = []
            default: continue
            }
        }
        guard let first = packets.first?.first, duration > 0 else { return nil }
        self.packets = packets
        // Частота записана только в заголовке файла, но её выдаёт число пакетов за известное время.
        let rate = Double(packets.count) * Self.framesPerPacket / duration
        sampleRate = TSAudioEnvelope.ADTSHeader.rates.min { abs($0 - rate) < abs($1 - rate) } ?? 44_100
        // Пакет моно начинается с элемента SCE (000), стерео — с CPE (001).
        channels = first >> 5 == 0 ? 1 : 2
    }

    private static func number(_ b: [UInt8], _ at: Int) -> Int? {
        guard at >= 0, at + 4 <= b.count else { return nil }
        return b[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) }
    }

    private static func boxes(_ b: [UInt8], _ range: Range<Int>) -> [(type: String, body: Range<Int>)] {
        var found: [(type: String, body: Range<Int>)] = [], at = range.lowerBound
        while at + 8 <= range.upperBound, let size = number(b, at), size >= 8, at + size <= range.upperBound {
            found.append((String(decoding: b[(at + 4)..<(at + 8)], as: UTF8.self), (at + 8)..<(at + size)))
            at += size
        }
        return found
    }

    private static func sampleSizes(_ b: [UInt8], _ traf: Range<Int>) -> [Int] {
        var common = 0, sizes: [Int] = []
        for box in boxes(b, traf) {
            guard let word = number(b, box.body.lowerBound) else { continue }
            let flags = word & 0xFF_FFFF
            if box.type == "tfhd", flags & 0x10 != 0 {
                let before = (flags & 0x1 != 0 ? 8 : 0) + (flags & 0x2 != 0 ? 4 : 0) + (flags & 0x8 != 0 ? 4 : 0)
                common = number(b, box.body.lowerBound + 8 + before) ?? 0
            } else if box.type == "trun", let count = number(b, box.body.lowerBound + 4), count <= b.count {
                var at = box.body.lowerBound + 8 + (flags & 0x1 != 0 ? 4 : 0) + (flags & 0x4 != 0 ? 4 : 0)
                let step = [0x100, 0x200, 0x400, 0x800].reduce(0) { $0 + (flags & $1 != 0 ? 4 : 0) }
                for _ in 0..<count {
                    sizes.append(flags & 0x200 == 0 ? common : number(b, at + (flags & 0x100 != 0 ? 4 : 0)) ?? 0)
                    at += step
                }
            }
        }
        return sizes
    }
}
