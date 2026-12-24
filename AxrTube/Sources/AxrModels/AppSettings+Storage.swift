import Foundation

/// Как настройки записываются. Поле, которого нет в старой записи или которое
/// не читается, остаётся со значением по умолчанию и не портит остальные.
extension AppSettings: Codable {
    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private struct Field {
        let read: (inout AppSettings, KeyedDecodingContainer<Key>) -> Void
        let write: (AppSettings, inout KeyedEncodingContainer<Key>) throws -> Void

        init<Value: Codable>(_ name: String, _ path: WritableKeyPath<AppSettings, Value>) {
            let key = Key(stringValue: name)
            read = { settings, saved in
                if let value = try? saved.decode(Value.self, forKey: key) { settings[keyPath: path] = value }
            }
            write = { settings, saved in try saved.encode(settings[keyPath: path], forKey: key) }
        }
    }

    /// Имена уже записаны на телефонах: свойство можно переименовать, имя нельзя.
    private static var fields: [Field] { [
        Field("settingsVersion", \.settingsVersion),
        Field("preferredQuality", \.preferredQuality),
        Field("playbackSpeed", \.playbackSpeed),
        Field("videoGravityMode", \.videoGravityMode),
        Field("autoplayEnabled", \.autoplayEnabled),
        Field("loopEnabled", \.loopEnabled),
        Field("shuffleEnabled", \.shuffleEnabled),
        Field("queueShuffleEnabled", \.queueShuffleEnabled),
        Field("prefetchUpNextEnabled", \.prefetchUpNextEnabled),
        Field("backgroundPlaybackEnabled", \.backgroundPlaybackEnabled),
        Field("pipEnabled", \.pipEnabled),
        Field("miniPlayerEnabled", \.miniPlayerEnabled),
        Field("landscapeAlwaysPlay", \.landscapeAlwaysPlay),
        Field("seekBackSeconds", \.seekBackSeconds),
        Field("seekForwardSeconds", \.seekForwardSeconds),
        Field("controlsHideTimeout", \.controlsHideTimeout),
        Field("preferredAudioLanguage", \.preferredAudioLanguage),
        Field("preferredCaptionLanguage", \.preferredCaptionLanguage),
        Field("subtitlesLanguage", \.subtitlesLanguage),
        Field("airPlayMixesWithOtherAudio", \.airPlayMixesWithOtherAudio),
        Field("oscilloscopeEnabled", \.oscilloscopeEnabled),
        Field("scopeStyle", \.scopeStyle),
        Field("dataSaver", \.dataSaver),
        Field("combatMode", \.combatMode),
        Field("audioOnlyMode", \.audioOnlyMode),
        Field("lowBandwidthAudioMode", \.lowBandwidthAudioMode),
        Field("watchLaterAutoDownload", \.watchLaterAutoDownload),
        Field("deleteSavedAfterWatching", \.deleteSavedAfterWatching),
        Field("newsAutoDownload", \.newsAutoDownload),
        Field("newsSkippedChannels", \.newsSkippedChannels),
        Field("offlineAutoSaveMode", \.offlineAutoSaveMode),
        Field("offlineStorageLimitMB", \.offlineStorageLimitMB),
        Field("downloadsWiFiOnly", \.downloadsWiFiOnly),
        Field("hideShorts", \.hideShorts),
        Field("hideLiveShorts", \.hideLiveShorts),
        Field("hideVideoPremieres", \.hideVideoPremieres),
        Field("showMovies", \.showMovies),
        Field("hideWatched", \.hideWatched),
        Field("combatCovers", \.combatCovers),
        Field("greenCovers", \.greenCovers),
        Field("spokenTranscript", \.spokenTranscript),
        Field("transcriptStyle", \.transcriptStyle),
        Field("historyState", \.historyState),
        Field("blockedChannels", \.blockedChannels),
        Field("appearance", \.appearance),
        Field("themeName", \.themeName),
        Field("compactThumbnails", \.compactThumbnails),
        Field("compactSearchCards", \.compactSearchCards),
        Field("compactMediaLibraryCards", \.compactMediaLibraryCards),
        Field("experimentalEDRPressGlowEnabled", \.experimentalEDRPressGlowEnabled),
        Field("dynamicIslandMode", \.dynamicIslandMode),
        Field("sponsorBlockEnabled", \.sponsorBlockEnabled),
        Field("sponsorBlockActions", \.sponsorBlockActions),
        Field("sponsorBlockMinSegmentDuration", \.sponsorBlockMinSegmentDuration),
        Field("sponsorBlockExcludedChannels", \.sponsorBlockExcludedChannels),
    ] }

    public init(from decoder: Decoder) throws {
        self.init()
        settingsVersion = 0 // у записи без номера самый старый формат
        let saved = try decoder.container(keyedBy: Key.self)
        for field in Self.fields { field.read(&self, saved) }
        #if os(iOS)
        // Прежний «Только аудио» лишь прятал картинку. Теперь это режим «Экономия: всегда».
        if audioOnlyMode, !saved.contains(Key(stringValue: "dataSaver")) {
            (dataSaver, audioOnlyMode) = (.always, false)
        }
        #endif
    }

    public func encode(to encoder: Encoder) throws {
        var saved = encoder.container(keyedBy: Key.self)
        for field in Self.fields { try field.write(self, &saved) }
    }
}
