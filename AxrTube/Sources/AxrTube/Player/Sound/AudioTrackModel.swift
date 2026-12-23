import AVFoundation
import AxrTubeCore
import Observation

private let log = AppLog(category: "Player")

/// Звуковые дорожки играющего ролика.
@MainActor
@Observable
final class AudioTrackModel {
    private(set) var tracks: [AudioTrack] = []
    private(set) var selected: AudioTrack?

    @ObservationIgnored private let player: AVPlayer
    @ObservationIgnored private var group: AVMediaSelectionGroup?
    @ObservationIgnored private var options: [AudioTrack.ID: AVMediaSelectionOption] = [:]
    @ObservationIgnored private var reading: Task<Void, Never>?

    init(player: AVPlayer) { self.player = player }

    func reset() {
        reading?.cancel()
        (tracks, selected, group, options) = ([], nil, nil, [:])
    }

    /// `nil` возвращает выбор системе.
    func select(_ track: AudioTrack?) {
        selected = track
        if let item = player.currentItem, let group { apply(to: item, in: group) }
    }

    func read(from item: AVPlayerItem, wanted: String?) {
        reading?.cancel()
        reading = Task { [weak self] in
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
                  let self, !Task.isCancelled, player.currentItem === item, !group.options.isEmpty else { return }
            show(group, of: item, wanted: wanted)
        }
    }

    private func show(_ group: AVMediaSelectionGroup, of item: AVPlayerItem, wanted: String?) {
        let found = AudioTrackChoice.tracks(group.options.map { SoundRendition($0, in: group) })
        self.group = group
        options = Dictionary(uniqueKeysWithValues: zip(found.map(\.id), group.options))
        // После смены качества в плейлисте бывает меньше дорожек: известный список остаётся.
        if found.count >= tracks.count {
            tracks = found
            selected = AudioTrackChoice.automatic(found, wanted: wanted, phone: Locale.preferredLanguages)
        }
        apply(to: item, in: group)
        log.notice("[audio] дорожек \(found.count), выбрана \(selected?.languageCode ?? "системой")")
    }

    private func apply(to item: AVPlayerItem, in group: AVMediaSelectionGroup) {
        if let selected, let option = options[selected.id] {
            item.select(option, in: group)
        } else {
            item.selectMediaOptionAutomatically(in: group)
        }
    }
}

private extension SoundRendition {
    init(_ option: AVMediaSelectionOption, in group: AVMediaSelectionGroup) {
        let language = option.locale?.identifier ?? option.extendedLanguageTag
        self.init(
            language: language ?? "und",
            isMain: option.hasMediaCharacteristic(.isMainProgramContent),
            // AVFoundation может вернуть другой объект для той же дорожки.
            isDefault: group.defaultOption.map {
                $0 === option || (language != nil && ($0.locale?.identifier ?? $0.extendedLanguageTag) == language)
            } ?? false,
            isDub: option.hasMediaCharacteristic(.isAuxiliaryContent)
        )
    }
}
