// swift-tools-version:6.2
import PackageDescription

/// Встроенный браузер iPhone. Mac указан ради тестов: движок страниц там тот же.
let package = Package(
    name: "WebStage",
    platforms: [.iOS(.v26), .macOS(.v14)],
    products: [.library(name: "WebStage", targets: ["WebStage"])],
    targets: [
        .target(name: "WebStage", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "WebStageTests", dependencies: ["WebStage"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
