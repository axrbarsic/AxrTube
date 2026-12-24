#if os(iOS)
import AxrTubeCore
import UIKit

/// Следит за здоровьем приложения целый день и пишет в журнал: сбои, замирания экрана,
/// нехватку памяти и места, перегрев.
@MainActor
public final class AppWatch {
    public static let shared = AppWatch()

    private let log = AppLog(category: "App")
    private let mark = SavedValue<LaunchMark>("axr.journal.launch.v1")
    private var state = LaunchMark(version: AppVersion.current, isOnScreen: false)
    private var observers: [NSObjectProtocol] = []
    private lazy var hangs = HangWatch { [log] seconds, isOver in
        let time = seconds.formatted(.number.precision(.fractionLength(1)))
        log.error(isOver ? "[hang] экран не отвечал \(time) с" : "[hang] экран не отвечает уже \(time) с")
    }

    public func start() {
        guard observers.isEmpty else { return }
        if let verdict = mark.load()?.verdict(current: AppVersion.current) { log.error("[launch] \(verdict)") }
        log.notice("[launch] версия \(AppVersion.current), iOS \(UIDevice.current.systemVersion), \(conditions)")
        mark.save(state)
        JournalCloud.shared.start()
        watch(UIApplication.didReceiveMemoryWarningNotification) { watch in
            watch.state.hadMemoryWarning = true
            watch.mark.save(watch.state)
            watch.log.error("[memory] iPhone просит освободить память")
        }
        watch(ProcessInfo.thermalStateDidChangeNotification) { $0.log.notice("[heat] \($0.conditions)") }
        watch(.NSProcessInfoPowerStateDidChange) { $0.log.notice("[power] \($0.conditions)") }
    }

    public func set(isOnScreen: Bool) {
        guard state.isOnScreen != isOnScreen else { return }
        state.isOnScreen = isOnScreen
        if isOnScreen { state.hadMemoryWarning = false }
        mark.save(state)
        hangs.set(isActive: isOnScreen)
        log.notice(isOnScreen ? "[phase] на экране, \(conditions)" : "[phase] ушло с экрана")
        JournalCloud.shared.send(isUrgent: !isOnScreen)
    }

    private var conditions: String {
        let heat = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "не греется"
        case .fair: "тёплый"
        case .serious: "горячий"
        case .critical: "перегрет"
        @unknown default: "нагрев неизвестен"
        }
        let free = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityKey]))?
            .volumeAvailableCapacity.map { "свободно \($0 >> 20) МБ" } ?? "место неизвестно"
        return "\(heat), \(free)" + (ProcessInfo.processInfo.isLowPowerModeEnabled ? ", экономия заряда" : "")
    }

    private func watch(_ name: Notification.Name, _ action: @escaping @MainActor (AppWatch) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        })
    }
}
#endif
