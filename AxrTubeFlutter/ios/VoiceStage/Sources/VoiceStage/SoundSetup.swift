#if os(iOS)
import AVFoundation

/// Как приложение пользуется звуком iPhone. Плеер роликов ставит своё перед каждым пуском, а мы после себя возвращаем, как было.
struct SoundSetup {
    private let category: AVAudioSession.Category
    private let mode: AVAudioSession.Mode
    private let options: AVAudioSession.CategoryOptions
    private static var session: AVAudioSession { .sharedInstance() }

    static var now: SoundSetup { SoundSetup(category: session.category, mode: session.mode, options: session.categoryOptions) }

    /// Слушать и говорить разом: слышит сам телефон, говорит громкий динамик или наушники в полном качестве.
    /// Обычный звук iPhone чистит от шума сам, а для измерений отдаёт как есть.
    static func listen(withoutNoise: Bool) throws {
        try session.setCategory(.playAndRecord, mode: withoutNoise ? .default : .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try session.setActive(true)
        if let own = session.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? session.setPreferredInput(own) }
    }

    /// Только говорить. Идёт запись — она уже умеет и это.
    static func speak() throws {
        if session.category != .playback, session.category != .playAndRecord { try session.setCategory(.playback, mode: .spokenAudio) }
        try session.setActive(true)
    }

    func restore() {
        // Ролик уже играет и поставил своё.
        guard Self.session.category == .playAndRecord else { return }
        try? Self.session.setPreferredInput(nil)
        // До нас звук мог быть ещё не настроен: тогда готовим его для роликов.
        let isPlayer = category == .playback
        try? Self.session.setCategory(.playback, mode: isPlayer ? mode : .spokenAudio, options: isPlayer ? options : [])
    }
}
#endif
