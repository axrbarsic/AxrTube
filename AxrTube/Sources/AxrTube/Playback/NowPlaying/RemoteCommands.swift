#if os(iOS) || os(macOS)
import MediaPlayer

enum RemoteCommand: Equatable, Sendable {
    case play, pause, toggle, next, previous
    case skip(TimeInterval)
    case seek(TimeInterval)
}

/// Кнопки экрана блокировки и наушников. Живут столько же, сколько плеер:
/// пауза, фон и смена ролика их не снимают.
@MainActor
final class RemoteCommands {
    nonisolated(unsafe) private var targets: [(command: MPRemoteCommand, token: Any)] = []

    deinit { targets.forEach { $0.command.removeTarget($0.token) } }

    func install(_ handler: @escaping @MainActor (RemoteCommand) -> Void) {
        guard targets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand, handler) { _ in .play }
        add(center.pauseCommand, handler) { _ in .pause }
        add(center.togglePlayPauseCommand, handler) { _ in .toggle }
        center.skipForwardCommand.preferredIntervals = [10]
        add(center.skipForwardCommand, handler) {
            .skip(($0 as? MPSkipIntervalCommandEvent)?.interval ?? 10)
        }
        center.skipBackwardCommand.preferredIntervals = [10]
        add(center.skipBackwardCommand, handler) {
            .skip(-(($0 as? MPSkipIntervalCommandEvent)?.interval ?? 10))
        }
        add(center.changePlaybackPositionCommand, handler) {
            .seek(($0 as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0)
        }
        add(center.nextTrackCommand, handler) { _ in .next }
        add(center.previousTrackCommand, handler) { _ in .previous }
    }

    /// Система зовёт обработчик не на главном потоке.
    private func add(_ command: MPRemoteCommand, _ handler: @escaping @MainActor (RemoteCommand) -> Void,
                     _ translate: @escaping @Sendable (MPRemoteCommandEvent) -> RemoteCommand) {
        let token = command.addTarget { @Sendable event in
            let action = translate(event)
            Task { @MainActor in handler(action) }
            return .success
        }
        targets.append((command, token))
    }
}
#endif
