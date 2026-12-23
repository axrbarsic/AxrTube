import Foundation
import AVFoundation
import Observation
import os
import MediaPlayer
import AxrTubeCore

private let playerLog = AppLog(category: "Player")

extension PlaybackViewModel {
    func setupAudioScopeObserver() {
        audioScopeItemObservation = player.observe(\.currentItem, options: [.new]) { [weak self] player, _ in
            let item = player.currentItem
            Task { @MainActor [weak self, weak item] in
                guard let self, self.player.currentItem === item else { return }
                // Reject stale nil/item events before cancelling the new capture.
                self.audioScopeInstallationTask?.cancel()
                guard let item, self.player.currentItem === item,
                      let videoID = self.currentVideo?.id else { return }
                self.audioScopeInstallationTask = Task { @MainActor [weak self, weak item] in
                    guard let self, let item else { return }
                    // Из потока iOS живой звук не отдаёт, поэтому волна берётся из скачанных сегментов.
                    if (item.asset as? AVURLAsset)?.url.host == "127.0.0.1" {
                        let scope = StreamAudioScope(videoID: videoID, player: self.player)
                        scope.start()
                        self.streamAudioScope = scope
                        RealtimeAudioScopeRegistry.shared.activate(scope)
                        return
                    }
                    do {
                        let attachment = try await RealtimeAudioScopeCapture.makeAttachment(
                            on: item,
                            videoID: videoID
                        )
                        guard !Task.isCancelled,
                              self.player.currentItem === item,
                              self.currentVideo?.id == videoID else { return }
                        item.audioMix = attachment.mix
                        RealtimeAudioScopeRegistry.shared.activate(attachment.context)
                    } catch {
                        playerLog.notice("[audio-scope] signal unavailable for \(videoID): \(error.localizedDescription)")
                    }
                }
            }
        }
    }
}
