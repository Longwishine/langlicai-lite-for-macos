// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "NativeLite",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NativeLite", targets: ["NativeLite"]),
        .executable(name: "NativeLiteUpdater", targets: ["NativeLiteUpdater"])
    ],
    targets: [
        .target(name: "UpdateSupport"),
        .executableTarget(name: "NativeLiteUpdater", dependencies: ["UpdateSupport"]),
        .executableTarget(name: "NativeLite", dependencies: ["UpdateSupport"], resources: [
            .copy("Resources/Badges"),
            .copy("Resources/Weather"),
            .copy("Resources/market_land_dots.txt"),
            .copy("Resources/market_coastlines.txt"),
            .copy("Resources/token_pool_us.json"),
            .copy("Resources/security_aliases.json"),
            .copy("Resources/news_security_aliases.json"),
            .copy("Resources/holding_news_aliases.json"),
            .copy("Resources/Fonts"),
            .copy("Resources/Artwork"),
            .copy("Resources/token_pool_cn.json"),
            .copy("Resources/token-badges.json"),
            .copy("Resources/TokenBadges"),
            .copy("Resources/heatmap_stocks.json"),
            .copy("Resources/heatmap_csi300.json")
        ]),
        .testTarget(name: "NativeLiteTests", dependencies: ["NativeLite", "UpdateSupport"], resources: [.copy("Fixtures")])
    ]
)
