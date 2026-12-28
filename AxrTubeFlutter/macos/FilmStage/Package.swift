// swift-tools-version:6.0
import PackageDescription

/// Фильмы из файлов и торрентов: MKV, AVI, DTS и TrueHD системный плеер Mac не открывает.
/// VLCKit (LGPL-2.1) в репозитории не лежит, его скачивает и сверяет `Tools/mac_build.sh`.
let package = Package(
    name: "FilmStage",
    platforms: [.macOS(.v14)],
    products: [.library(name: "FilmStage", targets: ["FilmStage"])],
    targets: [
        .binaryTarget(name: "VLCKit", path: "Vendor/VLCKit.xcframework"),
        .target(name: "FilmStage", dependencies: ["VLCKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
