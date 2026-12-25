import SwiftUI

/// Варианты, из которых выбирают в настройках. Значения записаны на телефонах.
public extension AppSettings {
    enum VideoGravityMode: String, Codable, CaseIterable, Sendable { case fit, fill }
    enum HistoryState: String, Codable, CaseIterable, Sendable { case enabled, disabled }
    enum SponsorBlockAction: String, Codable, CaseIterable, Sendable { case skip, showToast, nothing }
    enum OfflineAutoSaveMode: String, Codable, CaseIterable, Sendable { case off, audio, video }

    enum VideoQuality: String, Codable, CaseIterable, Sendable {
        case auto
        case q2160 = "2160p", q1440 = "1440p", q1080 = "1080p", q720 = "720p"
        case q480 = "480p", q360 = "360p", q240 = "240p", q144 = "144p"

        /// Высота кадра; `nil` у «Авто», потому что предела нет.
        public var maxHeight: Int? { Int(rawValue.dropLast()) }

        public static func from(height: Int) -> Self? { Self(rawValue: "\(height)p") }
    }

    /// Вид осциллографа в боевом режиме.
    enum ScopeStyle: String, Codable, CaseIterable, Sendable {
        /// `ridges` — прежнее имя «Волн 3D», под ним выбор хранится на телефоне.
        case fog, ridges, swarm, pulse, beam

        /// По кругу: так кнопка над осциллографом перебирает виды.
        public var next: Self {
            let all = Self.allCases
            return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
        }

        public var displayName: String {
            switch self {
            case .fog: "Туман"
            case .ridges: "Волны 3D"
            case .swarm: "Рой"
            case .pulse: "Импульс"
            case .beam: "Луч"
            }
        }
    }

    /// Вид бегущей стенограммы в боевом режиме.
    enum TranscriptStyle: String, Codable, CaseIterable, Sendable {
        case sheet, sea, wall, code, calm

        /// Кнопка на стенограмме перебирает живые виды по кругу, спокойный выбирают в настройках.
        public var next: Self {
            switch self {
            case .sheet: .sea
            case .sea: .wall
            case .wall: .code
            case .code, .calm: .sheet
            }
        }

        public var displayName: String {
            switch self {
            case .sheet: "Желе"
            case .sea: "Море слов"
            case .wall: "Монолит"
            case .code: "Код"
            case .calm: "Спокойный"
            }
        }
    }

    enum DataSaverMode: String, Codable, CaseIterable, Sendable {
        case off, cellular, always

        public var displayName: String {
            switch self {
            case .off: "Выкл"
            case .cellular: "На мобильной сети"
            case .always: "Всегда"
            }
        }
    }

    enum Appearance: String, Codable, CaseIterable, Sendable {
        /// `system` больше не предлагается, но встречается в старых записях.
        case system, dark, light, matrix

        public static let phoneChoices: [Self] = [.light, .dark, .matrix]

        public var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark, .matrix: .dark
            }
        }

        public func resolvedPhoneAppearance(systemScheme: ColorScheme) -> Self {
            guard self == .system else { return self }
            return systemScheme == .dark ? .dark : .light
        }

        public var displayName: String {
            switch self {
            case .system: "Как на устройстве"
            case .light: "Светлая тема"
            case .dark: "Тёмная тема"
            case .matrix: "Матрица"
            }
        }
    }

    /// Темы прежних версий. На iPhone вид задаёт `Appearance`, а это значение
    /// читают кнопка «Поделиться» и старые записи.
    enum ThemeName: String, Codable, CaseIterable, Sendable {
        case matrix = "Matrix", monochrome = "Monochrome", timeline = "Timeline"
        case colorWashDark = "ColorWashDark", colorWashLight = "ColorWashLight"
        case spatialDeck = "SpatialDeck", livingPoster = "LivingPoster"
        case signalMap = "SignalMap", prismRooms = "PrismRooms"

        public var colorScheme: ColorScheme? {
            [.monochrome, .timeline, .colorWashLight, .signalMap].contains(self) ? .light : .dark
        }

        /// Понимает и самые первые названия: System, Light и Dark.
        public static func migrated(rawValue: String) -> Self? {
            Self(rawValue: rawValue) ?? ["System": .matrix, "Dark": .matrix, "Light": .colorWashLight][rawValue]
        }

        public init(from decoder: Decoder) throws {
            self = Self.migrated(rawValue: try String(from: decoder)) ?? .matrix
        }
    }
}
