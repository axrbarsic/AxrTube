import AVFoundation

/// Сжимает фразу для дороги к телевизору: по Bluetooth несжатый звук шёл бы дольше, чем звучит. То же, что `Adts.kt`.
public enum Adts {
    private static let bits = 24000
    private static let rates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000]

    public static func pack(_ sound: [Int16], rate: Int, to thin: Int = 22050) -> Data? {
        guard !sound.isEmpty,
              let raw = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1, interleaved: true),
              let source = AVAudioPCMBuffer(pcmFormat: raw, frameCapacity: AVAudioFrameCount(sound.count)),
              let tight = AVAudioFormat(settings: [
                  AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: thin, AVNumberOfChannelsKey: 1,
              ]),
              let converter = AVAudioConverter(from: raw, to: tight)
        else { return nil }
        converter.bitRate = bits
        source.frameLength = source.frameCapacity
        sound.withUnsafeBufferPointer { source.int16ChannelData![0].update(from: $0.baseAddress!, count: sound.count) }
        var result = Data(), isGiven = false
        while true {
            let part = AVAudioCompressedBuffer(format: tight, packetCapacity: 32, maximumPacketSize: converter.maximumOutputPacketSize)
            var problem: NSError?
            let state = converter.convert(to: part, error: &problem) { _, status in
                status.pointee = isGiven ? .endOfStream : .haveData
                defer { isGiven = true }
                return isGiven ? nil : source
            }
            guard state != .error, let places = part.packetDescriptions else { return nil }
            for index in 0..<Int(part.packetCount) {
                let one = places[index], size = Int(one.mDataByteSize)
                result.append(contentsOf: head(size, rate: thin))
                result.append(Data(bytes: part.data + Int(one.mStartOffset), count: size))
            }
            if state == .endOfStream { return result }
        }
    }

    /// Заголовок перед каждым куском AAC: по нему телевизор узнаёт частоту и границы.
    static func head(_ size: Int, rate: Int) -> [UInt8] {
        let all = size + 7, place = rates.firstIndex(of: rate) ?? 0
        return [
            0xFF, 0xF1, UInt8(0x40 | place << 2), UInt8(0x40 | all >> 11), UInt8(all >> 3 & 0xFF), UInt8((all & 7) << 5 | 0x1F), 0xFC,
        ]
    }
}
