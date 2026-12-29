// swift-tools-version:6.2
import PackageDescription

/// Файлы и папки между своими устройствами. Общее для iPhone и Mac.
let package = Package(
    name: "Courier",
    platforms: [.iOS(.v26), .macOS(.v14)],
    products: [.library(name: "Courier", targets: ["Courier"])],
    targets: [
        .target(name: "Courier", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "CourierTests", dependencies: ["Courier"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
