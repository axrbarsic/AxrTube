import Foundation
#if os(macOS)
import VLCKit
#else
import MobileVLCKit
#endif

/// Дорожки и надписи внутри файла.
extension FilmPlayer {
    var sounds: [[String: Any]] {
        guard let player else { return [] }
        return tracks(player.audioTrackNames, player.audioTrackIndexes).map {
            ["language": "#\($0.0)", "name": $0.1, "original": false, "selected": $0.0 == Int(player.currentAudioTrackIndex)]
        }
    }

    var words: [[String: Any]] {
        guard let player else { return [] }
        return tracks(player.videoSubTitlesNames, player.videoSubTitlesIndexes).map {
            ["language": "#\($0.0)", "name": $0.1, "original": false, "selected": $0.0 == Int(player.currentVideoSubTitleIndex)]
        }
    }

    /// Строку «выключить» движок ставит в начало с номером −1.
    private func tracks(_ names: [Any], _ numbers: [Any]) -> [(Int, String)] {
        zip(numbers, names).compactMap { number, name in
            guard let index = (number as? NSNumber)?.intValue, index >= 0 else { return nil }
            return (index, name as? String ?? "Дорожка \(index)")
        }
    }
}
