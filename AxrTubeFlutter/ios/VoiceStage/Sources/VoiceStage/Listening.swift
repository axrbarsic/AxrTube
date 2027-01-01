#if os(iOS)
import AVFoundation
@_exported import class VoiceInterpreter.Crowd
@_exported import class VoiceInterpreter.Talk
@_exported import enum VoiceInterpreter.TalkNews
@_exported import struct VoiceInterpreter.TalkOrder

public extension Talk {
    /// Разговор с микрофона этого iPhone.
    convenience init(news: @escaping @Sendable (TalkNews) -> Void) {
        self.init(mic: { try Microphone(isQuiet: $0.isQuiet, withoutNoise: $0.withoutNoise) }, news: news)
    }

    /// Спрашивает человека один раз, дальше iPhone помнит ответ сам.
    static func mayListen() async -> Bool { await AVAudioApplication.requestRecordPermission() }
}
#endif
