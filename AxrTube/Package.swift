// swift-tools-version:6.2
import PackageDescription

/// Слои снизу вверх: каждый видит только те, что под ним.
let layers = ["AxrModels", "AxrNetwork", "AxrYouTube", "AxrStreaming", "AxrTubeCore", "AxrTube"]
let swift6: [SwiftSetting] = [.swiftLanguageMode(.v6)]

let package = Package(
    name: "AxrTube",
    // macOS нужен только для запуска тестов.
    platforms: [.iOS(.v26), .macOS(.v14)],
    products: [
        // Без экранов, для расширений.
        .library(name: "AxrTubeCore", targets: ["AxrTubeCore"]),
        .library(name: "AxrTube", targets: ["AxrTube"]),
    ],
    targets: layers.enumerated().map { place, layer in
        .target(name: layer, dependencies: layers[..<place].suffix(1).map { .init(stringLiteral: $0) }, swiftSettings: swift6)
    } + [
        .testTarget(
            name: "AxrTubeTests",
            dependencies: layers.map { .init(stringLiteral: $0) },
            resources: [.copy("Fixtures/progressive-audio.m4a"), .copy("Fixtures/YouTube")],
            swiftSettings: swift6
        ),
    ]
)
