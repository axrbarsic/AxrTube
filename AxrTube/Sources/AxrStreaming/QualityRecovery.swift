import Foundation

/// Что делать, если ролик не открылся после смены качества.
public enum QualityRecovery: Equatable, Sendable {
    /// YouTube отказал в доступе: нужен другой источник.
    case anotherSource
    /// Не открылось выбранное качество: вернуться к автоматическому.
    case automaticQuality
    /// iPhone не справился с декодированием: ограничить поток.
    case limitedBitrate
    case giveUp

    public init(after error: NSError, quality: AppSettings.VideoQuality, alreadyLimited: Bool) {
        if Self.isForbidden(error) {
            self = .anotherSource
        } else if quality != .auto {
            self = .automaticQuality
        } else if !alreadyLimited, error.domain == "AVFoundationErrorDomain", error.code == cannotDecode {
            self = .limitedBitrate
        } else {
            self = .giveUp
        }
    }

    private static func isForbidden(_ error: NSError) -> Bool {
        guard error.domain == NSURLErrorDomain else { return false }
        if error.code == NSURLErrorNoPermissionsToReadFile { return true }
        let response = error.userInfo["NSHTTPURLResponseKey"]
        let status = error.userInfo["statusCode"] as? Int ?? (response as? HTTPURLResponse)?.statusCode ?? response as? Int
        return error.code == NSURLErrorBadServerResponse && status == 403
    }
}

/// `AVError.decoderNotFound`; сам AVFoundation этому слою не нужен.
private let cannotDecode = -11833
