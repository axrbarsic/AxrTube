import AVFoundation

/// Сжимает фразу вдвое сильнее, чем `Adts`, а речь остаётся чистой: Opus. Телевизор узнаёт его по первым буквам;
/// дальше подряд идут куски, перед каждым два байта с его размером. Разбирает `OpusPack.kt`.
public enum OpusPack {
    static let mark = Data("AXRO".utf8)
    private static let bits = 16_000, rate = 24_000.0

    public static func pack(_ sound: [Int16], rate from: Int) -> Data? {
        // Куски по 60 мс: на каждый телевизор тратит время, и с обычными по 20 мс он едва успевал бы.
        var about = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1440,
            mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0
        )
        guard !sound.isEmpty,
              let raw = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(from), channels: 1, interleaved: true),
              let source = AVAudioPCMBuffer(pcmFormat: raw, frameCapacity: AVAudioFrameCount(sound.count)),
              let tight = AVAudioFormat(streamDescription: &about),
              let converter = AVAudioConverter(from: raw, to: tight)
        else { return nil }
        converter.bitRate = bits
        source.frameLength = source.frameCapacity
        sound.withUnsafeBufferPointer { source.int16ChannelData![0].update(from: $0.baseAddress!, count: sound.count) }
        var result = mark, isGiven = false
        while true {
            let part = AVAudioCompressedBuffer(format: tight, packetCapacity: 32, maximumPacketSize: max(converter.maximumOutputPacketSize, 1500))
            var problem: NSError?
            let state = converter.convert(to: part, error: &problem) { _, status in
                status.pointee = isGiven ? .endOfStream : .haveData
                defer { isGiven = true }
                return isGiven ? nil : source
            }
            guard state != .error, let places = part.packetDescriptions else { return nil }
            for index in 0..<Int(part.packetCount) {
                let one = places[index], size = Int(one.mDataByteSize)
                result.append(contentsOf: [UInt8(size >> 8), UInt8(size & 0xFF)])
                result.append(Data(bytes: part.data + Int(one.mStartOffset), count: size))
            }
            if state == .endOfStream { return result.count > mark.count ? result : nil }
        }
    }
}
