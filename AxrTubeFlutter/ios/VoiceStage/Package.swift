// swift-tools-version:6.2
import PackageDescription

/// Русский голос для iPhone. Mac указан ради тестов: расписание фраз проверяется без самого голоса.
let package = Package(
    name: "VoiceStage",
    platforms: [.iOS(.v26), .macOS(.v14)],
    products: [.library(name: "VoiceStage", targets: ["VoiceStage"])],
    targets: [
        // Движки приносит `Tools/voice_engine.sh iphone`, в репозитории их нет.
        .binaryTarget(name: "SherpaOnnxC", path: "Vendor/SherpaOnnxC.xcframework"),
        .binaryTarget(name: "onnxruntime", path: "Vendor/onnxruntime.xcframework"),
        .binaryTarget(name: "AxrInterpreter", path: "Vendor/AxrInterpreter.xcframework"),
        .target(name: "VoiceScript"),
        .target(name: "TaleFilm"),
        .target(name: "VoiceInterpreter", dependencies: ["AxrInterpreter", "VoiceScript"]),
        .target(
            name: "VoiceStage", dependencies: [
                "VoiceScript", "VoiceInterpreter", "TaleFilm", .target(name: "SherpaOnnxC", condition: .when(platforms: [.iOS])),
                .target(name: "onnxruntime", condition: .when(platforms: [.iOS])),
            ],
            linkerSettings: [.linkedLibrary("c++"), .linkedFramework("CoreML"), .linkedFramework("Accelerate")]
        ),
        .testTarget(name: "VoiceScriptTests", dependencies: ["VoiceScript"]),
        .testTarget(name: "TaleFilmTests", dependencies: ["TaleFilm"]),
        .testTarget(name: "VoiceInterpreterTests", dependencies: ["VoiceInterpreter"]),
    ]
)
