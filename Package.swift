// swift-tools-version: 5.9
import Foundation
import PackageDescription

let privacyInfo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Config/Info.plist").path

let package = Package(
    name: "LangLiCai",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "RuntimeCore",
            path: "Sources/RuntimeCore"
        ),
        .executableTarget(
            name: "LangLiCai",
            dependencies: ["RuntimeCore"],
            path: "Sources/LangLiCaiApp",
            resources: [
                .process("Resources/LiteWave.png")
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist", "-Xlinker", privacyInfo
                ])
            ]
        ),
        .testTarget(
            name: "RuntimeCoreTests",
            dependencies: ["RuntimeCore"],
            path: "Tests/RuntimeCoreTests"
        )
    ]
)
