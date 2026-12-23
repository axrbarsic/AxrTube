import Foundation

/// Языковая принадлежность аудиодорожек YouTube. Дорожки всех языков имеют один
/// itag, поэтому ключ кэша обязан включать голос: иначе дубляж и оригинал
/// перезаписывают друг друга.
enum HLSAudioVoice {
    package struct Entry: Equatable, Sendable {
        let url: URL
        let group: String?
        let language: String?
        let isDefault: Bool
        let isOriginal: Bool
        let isDubbed: Bool
    }

    package static func entries(in master: String, base: URL) -> [Entry] {
        master.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("#EXT-X-MEDIA:") else { return nil }
            let a = HLSPlaylistText.attributes(of: line)
            guard a["TYPE"] == "AUDIO",
                  let url = a["URI"].flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }) else { return nil }
            let label = ((a["NAME"] ?? "") + " " + decodedTags(a["YT-EXT-XTAGS"] ?? "")).lowercased()
            let dubbed = label.contains("dubbed") || label.contains("дубляж") || label.contains("дублирован")
            return Entry(url: url, group: a["GROUP-ID"], language: a["LANGUAGE"], isDefault: a["DEFAULT"] == "YES",
                         isOriginal: !dubbed && (label.contains("original") || label.contains("оригинал")),
                         isDubbed: dubbed)
        }
    }

    static func decodedTags(_ raw: String) -> String {
        let encoded = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = encoded + String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        return Data(base64Encoded: padded).map { String(decoding: $0, as: UTF8.self) } ?? raw
    }

    /// Ключ кэша для каждой аудиодорожки. У роликов с одним голосом ключ
    /// прежний, поэтому сохранённые ранее ролики остаются на месте.
    package static func keys(in master: String, base: URL) -> [URL: String] {
        let all = entries(in: master, base: base)
        var result: [URL: String] = [:]
        for (_, group) in Dictionary(grouping: all, by: \.group) {
            for entry in group {
                let plain = HLSPlaylistText.renditionKey(for: entry.url)
                guard group.count > 1 else { result[entry.url] = plain; continue }
                let voice = entry.isDubbed ? "dub" : (entry.isOriginal ? "orig" : "alt")
                result[entry.url] = plain + "-" + (entry.language ?? "und") + "-" + voice
            }
        }
        return result
    }
}

extension StreamSegmentCache {
    /// Ключи с учётом старых закреплённых роликов: если офлайн-копия оригинала
    /// уже лежит под ключом без языка, продолжаем пользоваться ею.
    func audioKeys(video: String, master: String, base: URL) -> [URL: String] {
        var keys = HLSAudioVoice.keys(in: master, base: base)
        guard isPinned(video) else { return keys }
        for (url, key) in keys {
            let plain = HLSPlaylistText.renditionKey(for: url)
            guard key != plain, !key.hasSuffix("-dub"),
                  hasNamed(video: video, name: "pl-" + plain),
                  !hasNamed(video: video, name: "pl-" + key) else { continue }
            keys[url] = plain
        }
        return keys
    }
}
