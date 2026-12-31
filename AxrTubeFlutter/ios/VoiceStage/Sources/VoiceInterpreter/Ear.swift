@preconcurrency import AVFoundation
import AxrInterpreter

/// Слышит речь в звуке ролика: TinyASR на самом iPhone, модели лежат в папке. Звук берёт из файла.
public final class Ear: @unchecked Sendable {
    /// Одна работа за раз: новая ждёт, пока прежняя остановится.
    private let work = DispatchQueue(label: "axr.ear", qos: .userInitiated)
    private let lock = NSLock()
    private var turn = 0
    private var away = false

    /// Столько звука подаётся за раз и столько хватает, чтобы узнать язык, секунды.
    private static let portion = 10.0, enough = 180.0
    static let rate = 16_000

    public init() {}

    /// Приложение свёрнуто: iPhone закрывает тех, кто в это время занимает процессор целиком.
    public var isAway: Bool {
        get { lock.withLock { away } }
        set { lock.withLock { away = newValue } }
    }

    /// На каком языке говорят; `nil` — речи не слышно.
    public func language(of file: URL, folder: String) async -> String? {
        await run { _ in
            var sound: [Float] = []
            try Self.read(file) { part in
                sound += part
                return Double(sound.count) < Self.enough * Double(Self.rate)
            }
            return Self.text(axr_ear_language(folder, sound, sound.count, UInt32(Self.rate)))
        }
    }

    /// Рассказывает услышанное по ходу дела: слова и до какого места, в секундах, звук уже прослушан. `false` — не вышло или остановили.
    public func hear(
        _ file: URL, folder: String, model: String, language: String, heard: @escaping @Sendable (_ words: String, _ place: Double) -> Void
    ) async -> Bool {
        await run { isOn in
            guard let ear = axr_ear_open(folder, model, language) else { return nil }
            defer { axr_ear_close(ear) }
            var hold: [Float] = [], place = 0.0
            func pass(_ sound: [Float]) -> Bool {
                let from = ProcessInfo.processInfo.systemUptime
                guard let words = Self.text(axr_ear_hear(ear, sound, sound.count, UInt32(Self.rate))) else { return false }
                place += Double(sound.count) / Double(Self.rate)
                heard(words, place)
                if self.isAway { Thread.sleep(forTimeInterval: (ProcessInfo.processInfo.systemUptime - from) * 4) }
                return isOn()
            }
            var isFine = true
            try Self.read(file) { part in
                hold += part
                guard Double(hold.count) >= Self.portion * Double(Self.rate) else { return isOn() }
                isFine = pass(hold)
                hold = []
                return isFine
            }
            guard isFine, isOn(), hold.isEmpty || pass(hold), pass([]) else { return nil }
            return true
        } ?? false
    }

    public func stop() { lock.withLock { turn += 1 } }

    private func run<Answer: Sendable>(_ job: @escaping @Sendable (_ isOn: () -> Bool) throws -> Answer?) async -> Answer? {
        let mine = lock.withLock {
            turn += 1
            return turn
        }
        return await withCheckedContinuation { answer in
            work.async {
                let isOn = { self.lock.withLock { self.turn == mine } }
                answer.resume(returning: isOn() ? autoreleasepool { try? job(isOn) } : nil)
            }
        }
    }

    private static func text(_ answer: UnsafeMutablePointer<CChar>?) -> String? {
        guard let answer else { return nil }
        defer { axr_interpreter_forget(answer) }
        return String(cString: answer)
    }

    /// Раскодирует звук файла в моно 16 кГц и отдаёт его частями; `false` в ответ — хватит.
    static func read(_ file: URL, _ take: ([Float]) throws -> Bool) throws {
        let asset = AVURLAsset(url: file), reader = try AVAssetReader(asset: asset)
        guard let track = first(of: asset) else { throw CocoaError(.fileReadCorruptFile) }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        defer { reader.cancelReading() }
        while let piece = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(piece) else { continue }
            let size = CMBlockBufferGetDataLength(block)
            let part = [Float](unsafeUninitializedCapacity: size / 4) { place, count in
                count = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: size, destination: place.baseAddress!) == noErr ? size / 4 : 0
            }
            if try !take(part) { return }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
    }

    /// Своей очереди можно подождать, пока система откроет файл.
    private static func first(of asset: AVURLAsset) -> AVAssetTrack? {
        final class Box: @unchecked Sendable { var track: AVAssetTrack? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        asset.loadTracks(withMediaType: .audio) { tracks, _ in
            box.track = tracks?.first
            done.signal()
        }
        done.wait()
        return box.track
    }
}
