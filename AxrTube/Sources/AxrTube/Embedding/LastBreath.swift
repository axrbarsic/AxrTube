import AxrTubeCore
import Foundation

/// Чем занимался плеер в последние секунды. Если приложение исчезло посреди ролика, следующий запуск это расскажет:
/// сам iPhone приложению о таком не сообщает.
struct LastBreath: Codable, Equatable {
    var version: String
    var at: Date
    var isPlaying: Bool
    var isOnScreen: Bool
    /// Почему звук молчал.
    var silence = ""
    /// Сколько памяти занято, МБ.
    var memory = 0

    private static let key = "axr.embedded.breath.v1"
    static func load() -> LastBreath? { SavedValue(key).load() }
    func save() { SavedValue(Self.key).save(self) }
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }

    /// После обновления прерванный ролик не сбой: установка закрывает приложение сама.
    func verdict(current: String) -> String? {
        guard version == current else { return nil }
        return "ролик ещё шёл, " + (isPlaying ? "звук играл" : "звук молчал (\(silence))")
            + (isOnScreen ? ", на экране" : ", свёрнуто") + ", память \(memory) МБ"
    }

    /// Столько же насчитывает система, когда решает, кого убрать.
    static var usedMemory: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint >> 20) : 0
    }
}
