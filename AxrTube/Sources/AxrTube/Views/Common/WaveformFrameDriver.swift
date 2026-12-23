#if os(iOS)
import Observation
import UIKit
import AxrTubeCore

/// Кадры живого осциллографа: опрашивает звук и сглаживает переходы.
@MainActor
@Observable
final class WaveformFrameDriver {
    private(set) var displayedTime: TimeInterval = 0
    private(set) var scopeState = ProgressiveAudioScopeState()
    private(set) var displayedSamples: [Float] = []
    private(set) var waveform: [Float] = []
    /// Полосы частот: читает их только видеочип, SwiftUI ради них не пересчитывается.
    @ObservationIgnored private(set) var bands: [Float] = []
    /// Есть ли живой звук. Меняется редко, поэтому экран следит за ним, а не за каждым замером.
    private(set) var hasEnvelope = false
    private var displayLink: CADisplayLink?
    private var videoID = ""
    private var lastSnapshotSequence: UInt64 = 0
    private var previousSamples: [Float] = []
    private var targetSamples: [Float] = []
    private var transitionStartedAt: CFTimeInterval = 0
    private var lastSnapshotPollAt: CFTimeInterval = 0
    private var constrainedMode: Bool?
    private var transitionDuration: CFTimeInterval = 1.0 / 30.0
    private var reduceMotion = false
    private var reportedFirstEnvelope = false

    func synchronize(
        videoID: String,
        time: TimeInterval,
        duration: TimeInterval,
        running: Bool,
        reduceMotion: Bool
    ) {
        if self.videoID != videoID {
            self.videoID = videoID
            scopeState = ProgressiveAudioScopeState()
            displayedSamples = []
            waveform = []
            bands = []
            hasEnvelope = false
            previousSamples = []
            targetSamples = []
            lastSnapshotSequence = 0
            lastSnapshotPollAt = 0
            reportedFirstEnvelope = false
        }
        displayedTime = PlaybackPositionPolicy.displayedPosition(observed: time, duration: duration)
        self.reduceMotion = reduceMotion
        guard running else { stop(); return }
        let constrained = ProcessInfo.processInfo.isLowPowerModeEnabled
            || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            || reduceMotion
        if let displayLink {
            if constrainedMode != constrained { configure(displayLink, constrained: constrained) }
        } else {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            configure(link, constrained: constrained)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    private func configure(_ link: CADisplayLink, constrained: Bool) {
        constrainedMode = constrained
        link.preferredFrameRateRange = EffectClock.range
        // Экономия и нагрев делают реже только опрос звука, кадры остаются плавными.
        transitionDuration = constrained ? 1.0 / 20.0 : 1.0 / 30.0
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        // The clock only follows AVPlayer observations. Rendering the scope must
        // not invent elapsed playback while a player is waiting for data or audio.
        updateScope(at: link.timestamp)
    }

    private func updateScope(at timestamp: CFTimeInterval) {
        // Capture may decode/aggregate segment samples. Throttle before
        // requesting a new envelope; fast render frames just interpolate.
        if timestamp - lastSnapshotPollAt >= transitionDuration {
            lastSnapshotPollAt = timestamp
            updateTarget(at: timestamp)
        }
        guard !targetSamples.isEmpty else { return }
        let progress = reduceMotion
            ? 1
            : min(1, max(0, (timestamp - transitionStartedAt) / transitionDuration))
        if progress >= 1 {
            if displayedSamples != targetSamples { displayedSamples = targetSamples }
            return
        }
        let interpolated = AudioScopeCadencePolicy.interpolate(
            from: previousSamples,
            to: targetSamples,
            progress: progress
        )
        if interpolated != displayedSamples { displayedSamples = interpolated }
    }

    private func updateTarget(at timestamp: CFTimeInterval) {
        if let snapshot = RealtimeAudioScopeRegistry.shared.snapshot(videoID: videoID),
           snapshot.sequence != lastSnapshotSequence {
            let identityChanged = scopeState.identity != snapshot.identity
            // На стыке сегментов кривой на мгновение нет: держится прежняя, чтобы луч не мигал.
            if identityChanged || !snapshot.waveform.isEmpty { waveform = snapshot.waveform }
            if identityChanged || !snapshot.bands.isEmpty { bands = snapshot.bands }
            scopeState.accept(identity: snapshot.identity, samples: snapshot.samples)
            let isLive = scopeState.phase == .realEnvelope
            if hasEnvelope != isLive { hasEnvelope = isLive }
            let incoming = AudioScopeCadencePolicy.resample(scopeState.samples)
            if identityChanged || displayedSamples.isEmpty {
                previousSamples = incoming
                displayedSamples = incoming
            } else {
                previousSamples = displayedSamples
            }
            targetSamples = incoming
            transitionStartedAt = timestamp
            lastSnapshotSequence = snapshot.sequence
            if !reportedFirstEnvelope {
                reportedFirstEnvelope = true
                AudioDiagnostics.shared.record(
                    source: "audio-scope",
                    event: "pcm-tap.first-envelope",
                    decision: "live",
                    itemID: videoID
                )
            }
        }
    }
}
#endif
