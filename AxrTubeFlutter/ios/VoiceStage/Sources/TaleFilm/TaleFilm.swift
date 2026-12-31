@preconcurrency import AVFoundation
import Foundation

/// Квадратное видео: готовый голос и текст, который бежит за ним. Снимается кусками, чтобы обрыв не стоил всей работы.
public enum TaleFilm {
    public struct Refusal: LocalizedError {
        public let errorDescription: String?
    }

    /// Кадры перед куском, которые только считаются: движение должно подхватиться с того же места.
    private static let runUp = 60

    /// Картинка без звука, время в миллисекундах. `sound` — моно, 16 бит, без заголовка. `false` — остановили.
    public static func draw(
        sound: URL, rate: Int, words: [FilmWord], from: Int, to end: Int, out: URL,
        isOn: @escaping @Sendable () -> Bool, onPart: @escaping @Sendable (Double) -> Void
    ) async throws -> Bool {
        let pcm = try Data(contentsOf: sound, options: .alwaysMapped), count = pcm.count / 2, fps = FilmLook.fps, side = FilmLook.side
        let seconds = Double(count) / Double(rate), frames = Int((seconds * Double(fps)).rounded(.up))
        let first = from * fps / 1000, last = min(frames, end * fps / 1000)
        guard first < last, !words.isEmpty else { throw Refusal(errorDescription: "Озвучки нет") }
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 1_200_000, AVVideoMaxKeyFrameIntervalKey: fps * 4, AVVideoExpectedSourceFrameRateKey: fps,
                // Кадры по порядку: так куски склеиваются без сдвигов.
                AVVideoAllowFrameReorderingKey: false, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        let canvas = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: side, kCVPixelBufferHeightKey as String: side,
        ])
        video.expectsMediaDataInRealTime = false
        writer.add(video)
        guard writer.startWriting() else { throw writer.error ?? Refusal(errorDescription: "Видео не началось") }
        writer.startSession(atSourceTime: .zero)

        let brush = FilmBrush(FilmLayout(words))
        func loud(_ frame: Int) -> Double { loudness(pcm, frame * rate / fps, rate / fps) }
        for frame in max(0, first - runUp)..<first { brush.move(time: Double(frame) / Double(fps), loudness: loud(frame)) }
        for frame in first..<last {
            guard isOn() else {
                writer.cancelWriting()
                return false
            }
            try await ready(video, writer)
            try autoreleasepool {
                var buffer: CVPixelBuffer?
                guard let pool = canvas.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                    throw writer.error ?? Refusal(errorDescription: "Нет памяти под кадр")
                }
                CVPixelBufferLockBaseAddress(buffer, [])
                if let context = FilmBrush.context(CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer)) {
                    let time = Double(frame) / Double(fps)
                    brush.draw(context, time: time, loudness: loud(frame), part: time / seconds)
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard canvas.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame - first), timescale: CMTimeScale(fps))) else {
                    throw writer.error ?? Refusal(errorDescription: "Кадр не записался")
                }
            }
            if frame % fps == 0 { onPart(Double(frame - first) / Double(last - first)) }
        }
        try await finish(writer, [video])
        return true
    }

    static func ready(_ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? Refusal(errorDescription: "Видео прервалось") }
            try await Task.sleep(for: .milliseconds(3))
        }
    }

    static func finish(_ writer: AVAssetWriter, _ inputs: [AVAssetWriterInput]) async throws {
        inputs.forEach { $0.markAsFinished() }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Refusal(errorDescription: "Видео не дописалось") }
    }

    private static func loudness(_ pcm: Data, _ from: Int, _ size: Int) -> Double {
        pcm.withUnsafeBytes { raw in
            let all = raw.bindMemory(to: Int16.self), end = min(all.count, from + size)
            guard from < end else { return 0 }
            let sum = all[from..<end].reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
            return (sum / Double(end - from)).squareRoot()
        }
    }
}
