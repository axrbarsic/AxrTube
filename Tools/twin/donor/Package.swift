// swift-tools-version:6.2
import PackageDescription

/// Стенд показывает экраны версии на Swift прямо на Mac: с них снимается образец для Flutter.
/// Пакет берётся из копии рядом, её готовит `shoot.sh`.
let package = Package(
    name: "Donor",
    platforms: [.macCatalyst(.v26)],
    products: [.executable(name: "Donor", targets: ["Donor"])],
    dependencies: [.package(path: ".work/AxrTube")],
    targets: [
        .executableTarget(name: "Donor", dependencies: [
            .product(name: "AxrTube", package: "AxrTube"), .product(name: "AxrTubeCore", package: "AxrTube"),
        ]),
    ]
)
