#if os(iOS)
import Foundation
import SherpaOnnxC
import VoiceScript

/// Голос Supertonic 3 через sherpa-onnx, знает 31 язык: весь на iPhone, сеть не нужна.
final class Voice {
    private let engine: OpaquePointer
    private let speaker: Int32
    let rate: Int

    init?(folder: String, speaker: Int) {
        let names = [
            "duration_predictor.int8.onnx", "text_encoder.int8.onnx", "vector_estimator.int8.onnx", "vocoder.int8.onnx",
            "tts.json", "unicode_indexer.bin", "voice.bin", "cpu",
        ]
        let paths = names.map { strdup($0 == "cpu" ? $0 : "\(folder)/\($0)") }
        defer { paths.forEach { free($0) } }
        func path(_ place: Int) -> UnsafePointer<CChar>? { paths[place].map { UnsafePointer($0) } }
        var config = SherpaOnnxOfflineTtsConfig()
        config.model.supertonic.duration_predictor = path(0)
        config.model.supertonic.text_encoder = path(1)
        config.model.supertonic.vector_estimator = path(2)
        config.model.supertonic.vocoder = path(3)
        config.model.supertonic.tts_json = path(4)
        config.model.supertonic.unicode_indexer = path(5)
        config.model.supertonic.voice_style = path(6)
        config.model.provider = path(7)
        config.model.num_threads = 2
        config.max_num_sentences = 1
        guard let engine = SherpaOnnxCreateOfflineTts(&config) else { return nil }
        self.engine = engine
        self.speaker = Int32(speaker)
        rate = Int(SherpaOnnxOfflineTtsSampleRate(engine))
    }

    func say(_ task: Script.Task) -> [Int16] { say(task.text, speed: task.speed, steps: task.steps, speaker: task.voice) }

    /// Чем больше шагов, тем чище голос и дольше работа.
    func say(_ text: String, speed: Double, steps: Int, language: String = "ru", speaker other: Int? = nil) -> [Int16] {
        "{\"lang\":\"\(language)\"}".withCString { extra in
            var how = SherpaOnnxGenerationConfig()
            how.silence_scale = 0.2
            how.speed = Float(speed)
            how.sid = other.map { Int32($0) } ?? speaker
            how.num_steps = Int32(steps)
            how.extra = extra
            guard let sound = SherpaOnnxOfflineTtsGenerateWithConfig(engine, text, &how, nil, nil) else { return [] }
            defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(sound) }
            return Script.trim(UnsafeBufferPointer(start: sound.pointee.samples, count: Int(sound.pointee.n)), rate: rate)
        }
    }

    deinit { SherpaOnnxDestroyOfflineTts(engine) }
}
#endif
