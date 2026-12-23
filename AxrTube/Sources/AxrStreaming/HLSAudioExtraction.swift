import Foundation

/// Pure helpers for saving YouTube's HLS audio rendition as an offline file.
/// YouTube serves audio renditions as packed AAC segments (ID3 + ADTS); the
/// segments concatenate into one ADTS stream once the ID3 tags are removed.
public enum HLSAudioExtraction {
    /// Only standalone renditions. A video variant's BANDWIDTH includes picture.
    public static func combatSources(formats: [VideoFormat], masterText: String = "", masterURL: URL? = nil,
                                     preferred: String? = nil, speechLanguage: String? = nil,
                                     deviceLanguages: [String] = Locale.preferredLanguages) -> [URL] {
        struct Choice {
            let url: URL
            let rate: Int
            let priority: Int
            let language: String?
            let original: Bool
            let dubbed: Bool
            /// Прямой файл AVPlayer скачивает целиком и сразу, поэтому он — последний вариант.
            let wholeFile: Bool
        }
        var choices: [Choice] = []
        func code(_ value: String?) -> String? {
            guard let raw = value?.split(separator: ".").first else { return nil }
            return LanguageCode.normalized(String(raw))
        }
        func add(_ url: URL, _ rate: Int, _ priority: Int, _ language: String?, _ name: String?, _ tags: String?,
                 wholeFile: Bool = false) {
            let path = url.pathComponents
            let raw = tags ?? path.firstIndex(of: "xtags").flatMap { path.dropFirst($0 + 1).first }
                ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "xtags" }?.value ?? ""
            let encoded = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            let padded = encoded + String(repeating: "=", count: (4 - encoded.count % 4) % 4)
            let metadata = Data(base64Encoded: padded).map { String(decoding: $0, as: UTF8.self) } ?? raw
            let label = ((name ?? "") + " " + metadata).lowercased()
            let dubbed = label.contains("dubbed") || label.contains("дубляж") || label.contains("дублирован")
            let original = !dubbed && (label.contains("original") || label.contains("оригинал"))
            choices.append(Choice(url: url, rate: rate, priority: priority, language: code(language),
                                  original: original, dubbed: dubbed, wholeFile: wholeFile))
        }
        func estimate(_ itag: Int?) -> Int {
            switch itag {
            case 139, 233: return 48_000
            case 140, 234: return 128_000
            case 141: return 256_000
            default: return Int.max
            }
        }
        if let base = masterURL {
            let variants = HLSPlaylistText.variants(in: masterText, base: base)
            let groups = Dictionary(grouping: variants, by: \.audioGroup)
            for line in masterText.components(separatedBy: .newlines) where line.hasPrefix("#EXT-X-MEDIA:") {
                let a = HLSPlaylistText.attributes(of: line)
                guard a["TYPE"] == "AUDIO",
                      let uri = a["URI"], !uri.isEmpty,
                      let url = URL(string: uri, relativeTo: base)?.absoluteURL, url.scheme == "https" else { continue }
                let path = url.pathComponents
                let tag = path.firstIndex(of: "itag").flatMap { path.dropFirst($0 + 1).first }
                    ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "itag" }?.value
                let group = a["GROUP-ID"].flatMap { groups[$0] } ?? []
                let matching = group.filter { code(a["LANGUAGE"]) == nil || code($0.audioContentID) == code(a["LANGUAGE"]) }
                let ids = Set(matching.compactMap(\.audioContentID))
                let variant = ids.count == 1 ? matching.first(where: { $0.audioContentID != nil }) : nil
                let tags = variant.flatMap { HLSPlaylistText.attributes(of: $0.infLine)["YT-EXT-XTAGS"] }
                add(url, estimate(tag.flatMap(Int.init)), a["DEFAULT"] == "YES" ? 0 : 1,
                    a["LANGUAGE"] ?? a["YT-EXT-AUDIO-CONTENT-ID"] ?? variant?.audioContentID,
                    a["NAME"], a["YT-EXT-XTAGS"] ?? tags)
            }
        }
        for format in formats {
            let mime = format.mimeType.lowercased()
            guard mime.split(separator: ";").first == "audio/mp4",
                  !mime.contains("codecs") || (mime.contains("mp4a") && !mime.contains(",")),
                  format.height == 0, format.width == 0, let url = format.url, url.scheme == "https" else { continue }
            let rate = format.bitrate ?? 0
            add(url, rate > 0 ? rate : estimate(format.itag), format.audioIsDefault ? 0 : 2,
                format.audioTrackID, format.audioTrackName, nil, wholeFile: true)
        }
        // Pin the voice before ranking bitrates, including every retry.
        let requested = code(preferred)
        let candidates = choices.filter { !$0.dubbed || (requested != nil && $0.language == requested) }
        let languages = Set(candidates.compactMap(\.language))
        let originals = candidates.filter(\.original)
        let preferredCodes = [requested, originals.first?.language, code(speechLanguage)]
            .compactMap { $0 } + deviceLanguages.compactMap(code)
        let selected = preferredCodes.first(where: languages.contains)
            ?? candidates.first(where: { $0.priority == 0 && $0.language != nil })?.language
            ?? candidates.compactMap(\.language).first
        if !originals.isEmpty && requested.map(languages.contains) != true {
            choices = originals.filter { $0.language == originals.first?.language }
        } else {
            choices = candidates.filter { $0.language == selected }
            if choices.contains(where: \.original) { choices.removeAll { !$0.original } }
        }
        var seen = Set<URL>()
        return choices.sorted { ($0.wholeFile ? 1 : 0, $0.rate, $0.priority) < ($1.wholeFile ? 1 : 0, $1.rate, $1.priority) }
            .map(\.url).filter { seen.insert($0).inserted }
    }
    /// То же, но с ключами кэша: HLS-дорожки можно вести через прокси.
    public static func combatTracks(formats: [VideoFormat], masterText: String, masterURL: URL?,
                                    preferred: String?, speechLanguage: String?,
                                    deviceLanguages: [String] = Locale.preferredLanguages)
        -> [(track: CombatAudioTrack, isHLS: Bool)] {
        let keys = masterURL.map { HLSAudioVoice.keys(in: masterText, base: $0) } ?? [:]
        let files = DirectFileHLS.master(formats: formats).map { HLSAudioVoice.keys(in: $0, base: URL(fileURLWithPath: "/")) } ?? [:]
        return combatSources(formats: formats, masterText: masterText, masterURL: masterURL, preferred: preferred,
                             speechLanguage: speechLanguage, deviceLanguages: deviceLanguages).map { url in
            (CombatAudioTrack(url: url, key: keys[url] ?? files[url] ?? HLSPlaylistText.renditionKey(for: url),
                              preferredLanguage: preferred), keys[url] != nil)
        }
    }

    /// The audio rendition used by the highest-bandwidth variant (best quality).
    public static func bestAudioPlaylistURL(masterText: String, masterURL: URL) -> URL? {
        let lines = masterText.split(whereSeparator: \.isNewline).map(String.init)
        var audioByGroup: [String: URL] = [:]
        for line in lines where line.hasPrefix("#EXT-X-MEDIA:") && line.contains("TYPE=AUDIO") {
            guard let group = attribute("GROUP-ID", in: line),
                  let uri = attribute("URI", in: line),
                  let url = URL(string: uri, relativeTo: masterURL)?.absoluteURL else { continue }
            audioByGroup[group] = url
        }
        guard !audioByGroup.isEmpty else { return nil }
        let best = lines
            .filter { $0.hasPrefix("#EXT-X-STREAM-INF:") }
            .compactMap { line -> (Int, String)? in
                guard let group = attribute("AUDIO", in: line),
                      let bandwidth = attribute("BANDWIDTH", in: line).flatMap(Int.init) else { return nil }
                return (bandwidth, group)
            }
            .max { $0.0 < $1.0 }
        if let best, let url = audioByGroup[best.1] { return url }
        return audioByGroup.values.first
    }

    public static func segmentURLs(playlistText: String, playlistURL: URL) -> [URL] {
        playlistText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .compactMap { URL(string: $0, relativeTo: playlistURL)?.absoluteURL }
    }

    /// Removes a leading ID3v2 tag (HLS packed-audio timestamp) if present.
    public static func stripID3(_ data: Data) -> Data {
        let bytes = [UInt8](data.prefix(10))
        guard bytes.count == 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return data }
        // Syncsafe integer: 7 significant bits per byte.
        let size = bytes[6...9].reduce(0) { ($0 << 7) | Int($1 & 0x7F) }
        let footer = (bytes[5] & 0x10) != 0 ? 10 : 0
        let total = 10 + size + footer
        guard total <= data.count else { return data }
        return data.subdata(in: data.startIndex + total ..< data.endIndex)
    }

    /// Rejects a fMP4, MPEG-TS or error response before it can be given an
    /// .aac extension and shown as a completed, but unplayable, download.
    public static func startsWithCompleteADTSFrame(_ data: Data) -> Bool {
        let bytes = Array(data.prefix(7))
        guard bytes.count == 7, bytes[0] == 0xFF, (bytes[1] & 0xF6) == 0xF0 else { return false }
        let headerLength = (bytes[1] & 0x01) == 0 ? 9 : 7
        let frameLength = (Int(bytes[3] & 0x03) << 11) | (Int(bytes[4]) << 3) | Int(bytes[5] >> 5)
        return frameLength > headerLength && frameLength <= data.count
    }

    private static func attribute(_ name: String, in line: String) -> String? {
        guard let range = line.range(of: name + "=") else { return nil }
        let rest = line[range.upperBound...]
        if rest.hasPrefix("\"") {
            let body = rest.dropFirst()
            return body.firstIndex(of: "\"").map { String(body[..<$0]) }
        }
        return String(rest.prefix { $0 != "," })
    }
}
