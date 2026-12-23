import Foundation

/// Доступные качества из главного плейлиста HLS: высота кадра → адрес.
///
/// Если высота встречается несколько раз, берётся H.264: он есть на любом iPhone.
/// Среди равных — первый: у YouTube это оригинальная звуковая дорожка, а не перевод.
public func hlsVariants(in playlist: String, address: URL) -> [Int: URL] {
    var found: [Int: (url: URL, isH264: Bool)] = [:]
    var pending: (height: Int, isH264: Bool)?
    for line in playlist.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
        if line.hasPrefix("#") {
            // Адрес стоит сразу под своим описанием, любая другая метка их разделяет.
            pending = line.hasPrefix("#EXT-X-STREAM-INF:") ? line.firstMatch(of: /RESOLUTION=\d+x(\d+)/).flatMap { match in
                Int(match.1).map { ($0, line.contains(/CODECS="[^"]*avc1/)) }
            } : nil
        } else if let (height, isH264) = pending, let url = URL(string: line, relativeTo: address)?.absoluteURL {
            if found[height].map({ !$0.isH264 && isH264 }) ?? true { found[height] = (url, isH264) }
            pending = nil
        }
    }
    return found.mapValues(\.url)
}
