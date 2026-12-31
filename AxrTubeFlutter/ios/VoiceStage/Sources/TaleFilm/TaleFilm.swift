@preconcurrency import AVFoundation
import Foundation

/// Квадратное видео: готовый голос и текст, который бежит за ним.
public enum TaleFilm {
    public struct Refusal: LocalizedError {
        public let errorDescription: String?
    }

    /// `sound` — моно, 16 бит, без заголовка. `false` — остановили. Работает быстрее, чем видео идёт.
    public static func make(
        sound: URL, rate: Int, words: [FilmWord], to out: URL, isOn: @escaping @Sendable () -> Bool, onPart: @escaping @Sendable (Double) -> Void
    ) async throws -> Bool {
        let pcm = try Data(contentsOf: sound, options: .alwaysMapped), count = pcm.count / 2
        guard count > 0, !words.isEmpty else { throw Refusal(errorDescription: "Озвучки нет") }
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let side = FilmLook.side, fps = FilmLook.fps
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 1_200_000, AVVideoMaxKeyFrameIntervalKey: fps * 4, AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        let canvas = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: side, kCVPixelBufferHeightKey as String: side,
        ])
        let voice = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
        ])
        video.expectsMediaDataInRealTime = false
        voice.expectsMediaDataInRealTime = false
        writer.add(video)
        writer.add(voice)
        guard writer.startWriting() else { throw writer.error ?? Refusal(errorDescription: "Видео не началось") }
        writer.startSession(atSourceTime: .zero)

        let brush = FilmBrush(FilmLayout(words)), seconds = Double(count) / Double(rate), frames = Int((seconds * Double(fps)).rounded(.up))
        let format = try CMAudioFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        ))
        func ready(_ input: AVAssetWriterInput) async throws {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? Refusal(errorDescription: "Видео прервалось") }
                try await Task.sleep(for: .milliseconds(3))
            }
        }
        var said = 0
        for frame in 0..<frames {
            guard isOn() else {
                writer.cancelWriting()
                return false
            }
            // Звук идёт на секунду впереди: писатель складывает их рядом.
            while said < count, said < (frame + fps) * rate / fps {
                let size = min(rate / 4, count - said)
                try await ready(voice)
                guard voice.append(try chunk(pcm, said, size, rate, format)) else { throw writer.error ?? Refusal(errorDescription: "Звук не записался") }
                said += size
                // Иначе писатель ждал бы ещё звука и больше не брал кадров.
                if said == count { voice.markAsFinished() }
            }
            try await ready(video)
            try autoreleasepool {
                var buffer: CVPixelBuffer?
                guard let pool = canvas.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                    throw writer.error ?? Refusal(errorDescription: "Нет памяти под кадр")
                }
                CVPixelBufferLockBaseAddress(buffer, [])
                if let context = FilmBrush.context(CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer)) {
                    let time = Double(frame) / Double(fps)
                    brush.draw(context, time: time, loudness: loudness(pcm, frame * rate / fps, rate / fps), part: time / seconds)
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard canvas.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))) else {
                    throw writer.error ?? Refusal(errorDescription: "Кадр не записался")
                }
            }
            if frame % fps == 0 { onPart(Double(frame) / Double(frames)) }
        }
        video.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Refusal(errorDescription: "Видео не дописалось") }
        return true
    }

    private static func loudness(_ pcm: Data, _ from: Int, _ size: Int) -> Double {
        pcm.withUnsafeBytes { raw in
            let all = raw.bindMemory(to: Int16.self), end = min(all.count, from + size)
            guard from < end else { return 0 }
            let sum = all[from..<end].reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
            return (sum / Double(end - from)).squareRoot()
        }
    }

    private static func chunk(_ pcm: Data, _ from: Int, _ size: Int, _ rate: Int, _ format: CMAudioFormatDescription) throws -> CMSampleBuffer {
        let block = try CMBlockBuffer(length: size * 2)
        try pcm.withUnsafeBytes { raw in try block.replaceDataBytes(with: UnsafeRawBufferPointer(rebasing: raw[(from * 2)..<((from + size) * 2)])) }
        return try CMSampleBuffer(
            dataBuffer: block, formatDescription: format, numSamples: size,
            presentationTimeStamp: CMTime(value: CMTimeValue(from), timescale: CMTimeScale(rate)), packetDescriptions: []
        )
    }
}
