import Foundation

/// Помнит последние `size` отсчётов: из них вырезаем сказанную фразу.
public final class Tape: @unchecked Sendable {
    private let lock = NSLock()
    private let size: Int
    private var ring: [Int16]
    private var count = 0

    public init(_ size: Int) { (self.size, ring) = (size, Array(repeating: 0, count: size)) }

    public func clear() { lock.withLock { count = 0 } }

    public func add(_ sound: [Float]) {
        lock.withLock {
            for one in sound {
                ring[count % size] = Int16(min(max(one, -1), 1) * 32767)
                count += 1
            }
        }
    }

    /// Кусок файлом WAV, время в миллисекундах; `nil` — он уже забыт или ещё не записан.
    public func cut(from: Int, to: Int, rate: Int) -> Data? {
        lock.withLock {
            // Начало и конец слова тихие: берём чуть шире.
            let first = max(0, (from - 200) * rate / 1000), last = min(count, (to + 300) * rate / 1000)
            guard last > first, first >= count - size else { return nil }
            return Wave.file((first..<last).map { ring[$0 % size] }, rate: rate)
        }
    }
}

/// Отсчёты с заголовком WAV.
public enum Wave {
    public static func file(_ sound: [Int16], rate: Int) -> Data {
        let size = UInt32(sound.count * 2)
        var file = Data()
        func put(_ text: String) { file.append(contentsOf: text.utf8) }
        func put<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
        put("RIFF"); put(36 + size); put("WAVEfmt "); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16)); put("data"); put(size)
        sound.withUnsafeBytes { file.append(contentsOf: $0) }
        return file
    }
}
