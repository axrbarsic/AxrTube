import Foundation

/// Версия приложения: одно число, растёт на единицу с каждой установкой
/// (`Tools/new_version.py`). Оба поля Info.plist содержат одно и то же.
public enum AppVersion {
    public static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }
}
