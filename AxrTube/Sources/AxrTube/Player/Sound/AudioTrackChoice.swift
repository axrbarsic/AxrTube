import Foundation
import AxrTubeCore

/// Дорожка, какой её описывает плейлист.
struct SoundRendition: Equatable {
    var language: String
    var isMain = false
    var isDefault = false
    var isDub = false
}

/// Какая дорожка оригинальная и какую включить самому. AVFoundation здесь не нужен.
enum AudioTrackChoice {
    static let original = "original"

    static func tracks(_ renditions: [SoundRendition], names: Locale = .current) -> [AudioTrack] {
        let source = originalIndex(renditions)
        var used: [String: Int] = [:]
        return renditions.enumerated().map { index, rendition in
            let language = rendition.language
            // Язык может повториться: например, с описанием для незрячих.
            let copy = used[language, default: 0] + 1
            used[language] = copy
            return AudioTrack(
                id: copy == 1 ? language : "\(language)#\(copy)",
                name: names.localizedString(forIdentifier: language) ?? language,
                languageCode: language, isOriginal: index == source
            )
        }
    }

    /// Признаки идут от надёжного к слабому и годятся, только если выделяют одну дорожку:
    /// YouTube нередко ставит «основная» сразу всем переводам.
    private static func originalIndex(_ all: [SoundRendition]) -> Int? {
        func only(_ matches: (SoundRendition) -> Bool) -> Int? {
            let found = all.indices.filter { matches(all[$0]) }
            return found.count == 1 ? found[0] : nil
        }
        return only(\.isMain) ?? only(\.isDefault) ?? only { !$0.isDub } ?? all.indices.last
    }

    /// Выбор пользователя, затем языки телефона, оригинал и английский.
    static func automatic(_ tracks: [AudioTrack], wanted: String?, phone: [String]) -> AudioTrack? {
        let source = tracks.first(where: \.isOriginal)
        if let wanted {
            return wanted == original ? source ?? tracks.first : match(wanted, in: tracks) ?? source ?? tracks.first
        }
        return phone.lazy.compactMap { match($0, in: tracks) }.first
            ?? source ?? match("en", in: tracks) ?? tracks.first
    }

    private static func match(_ language: String, in tracks: [AudioTrack]) -> AudioTrack? {
        tracks.first { $0.languageCode == language }
            ?? tracks.first { base($0.languageCode) == base(language) }
    }

    /// «en» и «en-US» — один язык, а «fi» и «fil» — разные.
    private static func base(_ language: String) -> Substring {
        language.prefix { $0 != "-" && $0 != "_" }
    }
}
