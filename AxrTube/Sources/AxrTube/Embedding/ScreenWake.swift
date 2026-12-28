#if os(iOS)
import UIKit

/// Горит ли экран всё время, пока приложение открыто. Без просьбы снаружи плеер решает сам: идёт ролик — горит.
@MainActor
public enum ScreenWake {
    static private(set) var isAlways = false

    public static func setAlways(_ isNeeded: Bool) {
        isAlways = isNeeded
        if isNeeded { UIApplication.shared.isIdleTimerDisabled = true }
    }
}
#endif
