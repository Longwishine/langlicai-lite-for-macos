// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LangLiCai",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LedgerCore"),
        .executableTarget(name: "LangLiCai", dependencies: ["LedgerCore"], resources: [.process("Resources")]),
        .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"])
    ]
)
