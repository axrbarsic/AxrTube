public enum PlaybackSceneState: String, Codable, Sendable {
    case active
    case inactive
    case background
}

public enum PlaybackLifecyclePolicy {
    public static func shouldRunStallRecovery(
        scene: PlaybackSceneState,
        hasTrueAudioInterruption: Bool
    ) -> Bool {
        scene == .active && !hasTrueAudioInterruption
    }
}
