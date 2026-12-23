import AVFoundation
import MediaToolbox
import AxrTubeCore

struct RealtimeAudioScopeAttachment {
    let mix: AVAudioMix
    let context: AudioScopeTapContext
}

// MTAudioProcessingTap invokes these callbacks on CoreMedia-owned queues. Keep
// them outside the @MainActor attachment factory so Swift 6 does not inherit
// main-actor isolation for the C function pointers and trap at runtime.
private nonisolated func audioScopeTapInitialize(
    _ tap: MTAudioProcessingTap,
    _ clientInfo: UnsafeMutableRawPointer?,
    _ storageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    storageOut.pointee = clientInfo
}

private nonisolated func audioScopeTapFinalize(_ tap: MTAudioProcessingTap) {
    let storage = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<AudioScopeTapContext>.fromOpaque(storage).release()
}

private nonisolated func audioScopeTapPrepare(
    _ tap: MTAudioProcessingTap,
    _ maximumFrames: CMItemCount,
    _ format: UnsafePointer<AudioStreamBasicDescription>
) {
    let storage = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<AudioScopeTapContext>.fromOpaque(storage)
        .takeUnretainedValue()
        .prepare(format: format.pointee)
}

private nonisolated func audioScopeTapProcess(
    _ tap: MTAudioProcessingTap,
    _ frameCount: CMItemCount,
    _ flags: MTAudioProcessingTapFlags,
    _ bufferList: UnsafeMutablePointer<AudioBufferList>,
    _ framesOut: UnsafeMutablePointer<CMItemCount>,
    _ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    var timeRange = CMTimeRange.invalid
    let status = MTAudioProcessingTapGetSourceAudio(
        tap,
        frameCount,
        bufferList,
        flagsOut,
        &timeRange,
        framesOut
    )
    guard status == noErr else {
        framesOut.pointee = 0
        return
    }
    let storage = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<AudioScopeTapContext>.fromOpaque(storage)
        .takeUnretainedValue()
        .consume(
            bufferList: bufferList,
            frameCount: UInt32(framesOut.pointee),
            startsNewStream: flags & MTAudioProcessingTapFlags(kMTAudioProcessingTapFlag_StartOfStream) != 0
        )
}

enum RealtimeAudioScopeCapture {
    @MainActor
    static func makeAttachment(on item: AVPlayerItem, videoID: String) async throws -> RealtimeAudioScopeAttachment {
        guard let track = try await item.asset.loadTracks(withMediaType: .audio).first else {
            throw NSError(domain: "AxrAudioScope", code: 1)
        }
        let context = RealtimeAudioScopeRegistry.shared.makeContext(videoID: videoID)
        let retainedContext = Unmanaged.passRetained(context)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: retainedContext.toOpaque(),
            init: audioScopeTapInitialize,
            finalize: audioScopeTapFinalize,
            prepare: audioScopeTapPrepare,
            unprepare: nil,
            process: audioScopeTapProcess
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard status == noErr, let tap else {
            retainedContext.release()
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return RealtimeAudioScopeAttachment(mix: mix, context: context)
    }
}
