import AVFoundation
import Foundation

/// Чем открывается ролик, который лежит на телефоне одним файлом.
public enum OfflineMediaKind: String, Codable, CaseIterable, Sendable {
    case video
    case audio
}
