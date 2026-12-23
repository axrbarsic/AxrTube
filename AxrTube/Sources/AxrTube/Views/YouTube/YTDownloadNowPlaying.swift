#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Live strip under the playing «Скачанные» row: play/pause, the audio
/// amplitude scope and a seek bar (kept from the original download cards).
struct YTDownloadNowPlaying: View {
    let vm: PlaybackViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                AxrHaptics.shared.perform(.playbackTransport)
                vm.togglePlayPause()
            } label: {
                Image(systemName: vm.videoEnded ? "arrow.counterclockwise" : (vm.isPlaying ? "pause.fill" : "play.fill"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(YTColor.chipSelectedText)
                    .frame(width: 40, height: 40)
                    .background(YTColor.chipSelected, in: Circle())
            }
            .buttonStyle(YTPressStyle())
            .accessibilityLabel(vm.videoEnded ? "Повторить" : (vm.isPlaying ? "Пауза" : "Воспроизвести"))
            AudioWaveformView(
                videoID: vm.currentVideo?.id ?? "",
                playbackTime: vm.isScrubbing ? vm.scrubTime : vm.currentTime,
                duration: vm.duration,
                availableRanges: audioSeekAvailableRanges(vm),
                isPlaying: vm.isPlaying,
                isScrubbing: vm.isScrubbing,
                onScrubBegan: { vm.beginScrubbing() },
                onScrubChanged: { vm.updateScrub(to: $0) },
                onScrubEnded: {
                    guard vm.isScrubbing else { return }
                    AxrHaptics.shared.perform(.seekCommit)
                    vm.commitScrub()
                },
                onScrubCancelled: { vm.cancelScrub() }
            )
        }
        .padding(10)
        .background(YTColor.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityIdentifier("downloads.nowPlaying")
    }
}
@MainActor
func audioSeekAvailableRanges(_ vm: PlaybackViewModel) -> [ClosedRange<Double>] {
    guard vm.duration > 0, vm.duration.isFinite else { return [] }
    if vm.isFullyCached || vm.currentVideo?.localFileURL != nil { return [0...vm.duration] }
    return vm.cachedTimeRanges + vm.bufferedTimeRanges
}
#endif
