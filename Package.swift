// swift-tools-version: 5.9
import Foundation
import PackageDescription

let privacyInfo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Config/Info.plist").path

let package = Package(
    name: "LangLiCai",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LedgerCore"),
        .executableTarget(
            name: "LangLiCai", dependencies: ["LedgerCore"], resources: [
                .process("Resources/LiteWave.png"),
                .process("Resources/heatmap_stocks.json"),
                .process("Resources/heatmap_csi300.json"),
                .process("Resources/token_pool_cn.json"),
                .process("Resources/token_pool_us.json"),
                .copy("Resources/HeatmapIcons")
            ],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                          "-Xlinker", "__info_plist", "-Xlinker", privacyInfo])]
        ),
        .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"])
    ]
)
