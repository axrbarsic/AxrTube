#if os(iOS) || os(macOS)
import AVFoundation

/// Что нужно русскому голосу поверх ролика.
extension EmbeddedPlayer {
    /// Звук действительно идёт, а не ждёт данных.
    public var isSounding: Bool { player.timeControlStatus == .playing && opening == nil && !isEnded }
    /// Скорость ролика прямо сейчас.
    public var pace: Float { player.rate }
    /// Громкость самого ролика: под голосом он звучит тише.
    public var softness: Float {
        get { player.volume }
        set { player.volume = newValue }
    }
}
#endif
