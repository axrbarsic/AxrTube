// swift-tools-version:6.2
import PackageDescription

/// Фильмы и торренты на iPhone. Готовые движки в репозитории не лежат: VLC (LGPL-2.1) скачивает, а rqbit (Apache-2.0)
/// собирает из исходников `Tools/ios_engines.sh`.
let package = Package(
    name: "FilmStage",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "FilmStage", targets: ["FilmStage"]),
        .library(name: "TorrentEngine", targets: ["TorrentEngine"]),
    ],
    targets: [
        .binaryTarget(name: "MobileVLCKit", path: "Vendor/MobileVLCKit.xcframework"),
        .binaryTarget(name: "AxrTorrents", path: "Vendor/AxrTorrents.xcframework"),
        .target(name: "FilmStage", dependencies: ["MobileVLCKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(
            name: "TorrentEngine", dependencies: ["AxrTorrents"], swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedFramework("Security"), .linkedFramework("SystemConfiguration")]
        ),
    ]
)
