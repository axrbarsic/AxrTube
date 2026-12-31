#if os(iOS)
import AVFoundation
import VoiceScript

/// Говорит одну фразу.
@MainActor
protocol Mouth {
    var isOver: Bool { get }
    func follow(isPlaying: Bool, speed: Float)
    func stop()
}

/// Звучит фраза на телевизоре, а телефон только следит, началась ли она и закончилась ли.
struct Mime: Mouth {
    let end: Double
    let player: any DubbedPlayer

    var isOver: Bool { player.place >= end }
    func follow(isPlaying: Bool, speed: Float) {}
    func stop() {}
}

/// Проигрывает одну готовую фразу и останавливается вместе с роликом.
@MainActor
final class Speaker: Mouth {
    private let player: AVAudioPlayer
    private var isAsked = false

    init?(_ speech: Speech, rate: Int) {
        guard !speech.sound.isEmpty, let player = try? AVAudioPlayer(data: Self.wave(speech.sound, rate: rate)) else { return nil }
        self.player = player
        player.enableRate = true
        player.prepareToPlay()
    }

    var isOver: Bool { isAsked && !player.isPlaying }

    func follow(isPlaying: Bool, speed: Float) {
        if speed > 0, player.rate != speed { player.rate = speed }
        guard isPlaying != isAsked else { return }
        if isPlaying { player.play() } else { player.pause() }
        isAsked = isPlaying
    }

    func stop() { player.stop() }

    /// Плееру нужен файл, поэтому к отсчётам добавляется заголовок WAV.
    static func wave(_ sound: [Int16], rate: Int) -> Data {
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
#endif
