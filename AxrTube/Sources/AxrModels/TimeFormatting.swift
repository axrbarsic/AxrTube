import Foundation

/// «1:05» или «1:01:05». Отрицательное время показывается как ноль.
public func formatDuration(_ time: TimeInterval) -> String {
    let seconds = time.isFinite ? max(0, Int(time)) : 0
    let tail = String(format: "%02d", seconds % 60)
    guard seconds >= 3600 else { return "\(seconds / 60):\(tail)" }
    return "\(seconds / 3600):" + String(format: "%02d", seconds / 60 % 60) + ":" + tail
}
