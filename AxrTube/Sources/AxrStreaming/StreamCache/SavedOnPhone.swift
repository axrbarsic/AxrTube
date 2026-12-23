import Foundation

/// Лежит ли ролик на телефоне: для карточки, где об этом надо сказать коротко.
public enum SavedOnPhone: Equatable, Sendable {
    /// Доля скачанного, 0…0,99. Ноль — ещё только готовится.
    case loading(Double)
    /// Скачан целиком и играет без сети.
    case ready(bytes: Int64)

    public init(_ entry: PinnedStream) {
        if entry.isComplete {
            self = .ready(bytes: entry.bytes)
        } else {
            self = .loading(entry.progress.isFinite ? min(max(entry.progress, 0), 0.99) : 0)
        }
    }

    public var label: String {
        switch self {
        case .loading(let part): Int(part * 100) > 0 ? "Скачано \(Int(part * 100))%" : "В очереди"
        case .ready(let bytes):
            bytes > 0 ? "Офлайн · " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : "Офлайн"
        }
    }
}
