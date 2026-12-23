import Foundation

/// HLS поверх прямых файлов ролика. У части свежих роликов YouTube перечисляет
/// плейлисты в мастере, но отвечает на них 404, хотя сами файлы mp4/m4a доступны.
/// Индекс `sidx` внутри файла даёт те же сегменты, поэтому кэш, запас вперёд и
/// экономия трафика работают как с обычным HLS.
public enum DirectFileHLS {
    package struct Index: Equatable, Sendable {
        /// Длина ftyp+moov: заголовок, нужный перед любым сегментом.
        var initLength: Int
        var segments: [(range: ClosedRange<Int>, duration: Double)]

        package static func == (a: Self, b: Self) -> Bool {
            a.initLength == b.initLength && a.segments.map(\.range) == b.segments.map(\.range)
                && a.segments.map(\.duration) == b.segments.map(\.duration)
        }
    }

    package enum Parsed: Equatable, Sendable {
        case index(Index)
        /// Индекс длиннее полученного куска: нужно столько байт с начала файла.
        case needs(Int)
        case unsupported
    }

    /// Первого куска хватает для заголовка и индекса ролика примерно до получаса.
    static let firstRead = 4096

    public static func isFile(_ url: URL) -> Bool { url.path.hasSuffix("/videoplayback") }

    package static func itag(of url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "itag" }?.value
    }

    package static func url(_ file: URL, range: ClosedRange<Int>) -> URL {
        let text = file.absoluteString
        return URL(string: text + (text.contains("?") ? "&" : "?") + "range=\(range.lowerBound)-\(range.upperBound)") ?? file
    }

    // MARK: Master

    /// Мастер-плейлист из форматов ответа плеера; `nil`, если файлов не хватает.
    public static func master(formats: [VideoFormat]) -> String? {
        struct Voice { let itag: String, url: URL, language: String?, name: String, original: Bool, dubbed: Bool, rate: Int, isDefault: Bool }
        let voices: [Voice] = formats.compactMap { format in
            guard format.mimeType.hasPrefix("audio/mp4"), let url = format.url, url.scheme == "https",
                  isFile(url), let itag = itag(of: url), ["139", "140"].contains(itag) else { return nil }
            let tags = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "xtags" }?.value ?? ""
            let label = ((format.audioTrackName ?? "") + " " + HLSAudioVoice.decodedTags(tags)).lowercased()
            // Вариант со сжатой громкостью имеет тот же itag и язык, второй раз он не нужен.
            guard !label.contains("drc") else { return nil }
            let dubbed = label.contains("dubbed") || label.contains("дубляж") || label.contains("дублирован")
            let original = !dubbed && (label.contains("original") || label.contains("оригинал"))
            // Идентификатор дорожки выглядит как «ru.4».
            let language = format.audioTrackID?.split(separator: ".").first.map(String.init)
            return Voice(itag: itag, url: url, language: language, name: format.audioTrackName ?? language ?? "Default",
                         original: original, dubbed: dubbed, rate: format.bitrate ?? 128_000, isDefault: format.audioIsDefault)
        }
        guard !voices.isEmpty else { return nil }
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-INDEPENDENT-SEGMENTS"]
        for itag in ["139", "140"] {
            let group = voices.filter { $0.itag == itag }
            let main = group.first(where: \.original) ?? group.first { $0.isDefault && !$0.dubbed }
                ?? group.first { !$0.dubbed } ?? group.first
            for voice in group {
                let kind = voice.dubbed ? " - dubbed" : (voice.original ? " - original" : "")
                let isMain = voice.url == main?.url
                let name = (voice.name + kind).replacingOccurrences(of: "\"", with: "'")
                lines.append("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"\(itag)\","
                    + (voice.language.map { "LANGUAGE=\"\($0)\"," } ?? "")
                    + "NAME=\"\(name)\",DEFAULT=\(isMain ? "YES" : "NO"),AUTOSELECT=YES,URI=\"\(voice.url.absoluteString)\"")
            }
        }
        let has = Set(voices.map(\.itag))
        var seen = Set<String>()
        for format in formats where format.mimeType.hasPrefix("video/mp4") && format.mimeType.contains("avc1")
            && !format.mimeType.contains("mp4a") {
            guard let url = format.url, url.scheme == "https", isFile(url), let itag = itag(of: url),
                  format.height > 0, seen.insert(itag).inserted,
                  let codec = format.mimeType.components(separatedBy: "codecs=\"").dropFirst().first?
                    .components(separatedBy: "\"").first else { continue }
            let group = (format.height <= 240 && has.contains("139")) || !has.contains("140") ? "139" : "140"
            let rate = (format.bitrate ?? format.height * 3000) + (group == "139" ? 50_000 : 130_000)
            lines.append("#EXT-X-STREAM-INF:BANDWIDTH=\(rate),CODECS=\"\(codec),\(group == "139" ? "mp4a.40.5" : "mp4a.40.2")\","
                + "RESOLUTION=\(max(format.width, 1))x\(format.height),AUDIO=\"\(group)\"")
            lines.append(url.absoluteString)
        }
        return seen.isEmpty ? nil : lines.joined(separator: "\n") + "\n"
    }

    // MARK: Media

    package static func parse(_ data: Data) -> Parsed {
        let bytes = [UInt8](data)
        func number(_ at: Int, _ count: Int) -> Int? {
            guard at >= 0, at + count <= bytes.count else { return nil }
            var value: UInt64 = 0
            for i in 0..<count { value = value << 8 | UInt64(bytes[at + i]) }
            return Int(exactly: value)
        }
        var at = 0
        while let size = number(at, 4), at + 8 <= bytes.count {
            guard size >= 8 else { return .unsupported }
            let type = String(decoding: bytes[(at + 4)..<(at + 8)], as: UTF8.self)
            if type == "mdat" || type == "moof" { return .unsupported }
            guard type == "sidx" else { at += size; continue }
            let end = at + size
            guard end <= bytes.count else { return .needs(end) }
            let version = bytes[at + 8]
            guard let scale = number(at + 16, 4), scale > 0 else { return .unsupported }
            let wide = version == 0 ? 4 : 8
            guard let firstOffset = number(at + 20 + wide, wide), let count = number(at + 22 + wide * 2, 2),
                  count > 0, at + 24 + wide * 2 + count * 12 <= end else { return .unsupported }
            var position = end + firstOffset
            var segments: [(range: ClosedRange<Int>, duration: Double)] = []
            for i in 0..<count {
                let entry = at + 24 + wide * 2 + i * 12
                // Старший бит — ссылка на вложенный индекс, YouTube таких не делает.
                guard let length = number(entry, 4), length > 0, length < 0x8000_0000,
                      let ticks = number(entry + 4, 4), ticks > 0 else { return .unsupported }
                segments.append((position...(position + length - 1), Double(ticks) / Double(scale)))
                position += length
            }
            return .index(Index(initLength: at, segments: segments))
        }
        // Заголовок целиком не влез: сам индекс начинается дальше.
        return at > 0 && at + 8 > bytes.count && at < 4_000_000 ? .needs(at + firstRead) : .unsupported
    }

    package static func playlist(_ file: URL, index: Index) -> String {
        let target = Int((index.segments.map(\.duration).max() ?? 1).rounded(.up))
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(target)", "#EXT-X-PLAYLIST-TYPE:VOD",
                     "#EXT-X-MAP:URI=\"\(url(file, range: 0...(index.initLength - 1)).absoluteString)\""]
        for segment in index.segments {
            lines.append("#EXTINF:\(String(format: "%.5f", locale: Locale(identifier: "en_US_POSIX"), segment.duration)),")
            lines.append(url(file, range: segment.range).absoluteString)
        }
        return lines.joined(separator: "\n") + "\n#EXT-X-ENDLIST\n"
    }
}

extension HLSCachingProxy {
    /// Плейлист дорожки: обычный HLS или собранный по индексу прямого файла.
    func fetchPlaylist(_ url: URL, headers: [String: String], allowsMobileNetwork: Bool = true) async throws -> Data {
        guard DirectFileHLS.isFile(url) else {
            return try await fetch(url, .streamAddress, headers: headers, allowsMobileNetwork: allowsMobileNetwork).0
        }
        var length = DirectFileHLS.firstRead
        for _ in 0..<4 {
            let part = DirectFileHLS.url(url, range: 0...(length - 1))
            let (data, _) = try await fetch(part, .streamAddress, headers: headers, allowsMobileNetwork: allowsMobileNetwork)
            switch DirectFileHLS.parse(data) {
            case .index(let index) where index.initLength > 0:
                return Data(DirectFileHLS.playlist(url, index: index).utf8)
            case .needs(let more) where more > length: length = more
            default: throw URLError(.cannotParseResponse)
            }
        }
        throw URLError(.cannotParseResponse)
    }

    /// Сервер ответил отказом на саму дорожку. Обрыв сети сюда не относится.
    func isRejected(_ error: any Error) -> Bool {
        [.badServerResponse, .noPermissionsToReadFile].contains((error as? URLError)?.code)
    }

    /// Загружает плейлисты, которые плеер попросит следом. `true` — YouTube их не отдаёт.
    func playlistsAreRejected(_ urls: [URL], session id: String, headers: [String: String]) async -> Bool {
        var rejected = false
        await withTaskGroup(of: (URL, Result<Data, any Error>).self) { group in
            for url in urls {
                group.addTask {
                    do { return (url, .success(try await self.fetchPlaylist(url, headers: headers))) } catch { return (url, .failure(error)) }
                }
            }
            for await (url, result) in group {
                switch result {
                case .success(let data): if session?.id == id { session?.prepared[url] = data }
                case .failure(let error): if isRejected(error) { rejected = true }
                }
            }
        }
        return rejected
    }
}
