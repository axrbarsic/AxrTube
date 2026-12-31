@preconcurrency import AVFoundation
import Foundation

/// Склейка: куски видео переписываются как есть, рядом ложится звук. Занимает секунды.
extension TaleFilm {
    /// `piece` — длина каждого куска, кроме последнего, миллисекунды. `false` — остановили.
    public static func join(
        _ parts: [URL], piece: Int, sound: URL, rate: Int, to out: URL,
        isOn: @escaping @Sendable () -> Bool, onPart: @escaping @Sendable (Double) -> Void
    ) async throws -> Bool {
        let pcm = try Data(contentsOf: sound, options: .alwaysMapped), count = pcm.count / 2
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let voice = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
        ])
        voice.expectsMediaDataInRealTime = false
        writer.add(voice)
        let format = try CMAudioFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        ))
        var video: AVAssetWriterInput?, said = 0
        for (number, part) in parts.enumerated() {
            let film = AVURLAsset(url: part)
            guard let track = try await film.loadTracks(withMediaType: .video).first else { throw Refusal(errorDescription: "Кусок видео пуст") }
            if video == nil {
                let about = try await track.load(.formatDescriptions).first
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: about)
                input.expectsMediaDataInRealTime = false
                writer.add(input)
                guard writer.startWriting() else { throw writer.error ?? Refusal(errorDescription: "Видео не началось") }
                writer.startSession(atSourceTime: .zero)
                video = input
            }
            guard let video else { continue }
            let reader = try AVAssetReader(asset: film), frames = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(frames)
            guard reader.startReading() else { throw reader.error ?? Refusal(errorDescription: "Кусок видео не читается") }
            let shift = CMTime(value: CMTimeValue(number * piece), timescale: 1000)
            while let frame = frames.copyNextSampleBuffer() {
                guard isOn() else {
                    reader.cancelReading()
                    writer.cancelWriting()
                    return false
                }
                guard frame.numSamples > 0 else { continue }
                let times = try frame.sampleTimingInfos().map {
                    CMSampleTimingInfo(duration: $0.duration, presentationTimeStamp: $0.presentationTimeStamp + shift, decodeTimeStamp: .invalid)
                }
                let moved = try CMSampleBuffer(copying: frame, withNewTiming: times)
                // Звук идёт на секунду впереди: писатель складывает их рядом.
                while said < count, Double(said) < (moved.presentationTimeStamp.seconds + 1) * Double(rate) {
                    let size = min(rate / 4, count - said)
                    try await ready(voice, writer)
                    guard voice.append(try chunk(pcm, said, size, rate, format)) else { throw writer.error ?? Refusal(errorDescription: "Звук не записался") }
                    said += size
                    // Иначе писатель ждал бы ещё звука и больше не брал кадров.
                    if said == count { voice.markAsFinished() }
                }
                try await ready(video, writer)
                guard video.append(moved) else { throw writer.error ?? Refusal(errorDescription: "Кадр не записался") }
            }
            guard reader.status == .completed else { throw reader.error ?? Refusal(errorDescription: "Кусок видео оборван") }
            onPart(Double(number + 1) / Double(parts.count))
        }
        guard let video else { throw Refusal(errorDescription: "Видео нет") }
        try await finish(writer, said < count ? [video, voice] : [video])
        return true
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
