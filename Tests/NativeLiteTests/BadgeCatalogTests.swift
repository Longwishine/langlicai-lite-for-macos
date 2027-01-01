import XCTest
import AppKit
import CryptoKit
@testable import NativeLite

final class BadgeCatalogTests:XCTestCase {
    func testHeatmapUsesCompleteRenderedArtworkForCatalog() throws {
        for stock in CatalogStock.us+CatalogStock.cn {
            let url=try XCTUnwrap(HeatmapBadgeArtwork.url(for:stock.id),stock.id)
            XCTAssertTrue(FileManager.default.fileExists(atPath:url.path),stock.id)
        }
        for symbol in ["AAPL","CIBR","HONA","VYLR","SPCX"] {
            XCTAssertNotNil(HeatmapBadgeArtwork.url(for:symbol),symbol)
        }
        XCTAssertEqual(HeatmapBadgeArtwork.url(for:"AAPL"),TokenArtworkCatalog.url(for:"AAPL"))
        XCTAssertEqual(HeatmapBadgeArtwork.url(for:"CIBR"),BadgeCatalog.bundled.url(for:"CIBR"))
    }
    func testAndroidRenderedBadgeAssets() throws {
        struct Manifest:Decodable {
            struct Asset:Decodable { let symbol:String; let file:String; let sha256:String }
            let assets:[Asset]
        }
        let url=try XCTUnwrap(Bundle.module.url(forResource:"android-badge-assets",withExtension:"json",subdirectory:"Fixtures"))
        let manifest=try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:url))
        XCTAssertEqual(manifest.assets.count,70)
        for asset in manifest.assets {
            let image=try XCTUnwrap(BadgeCatalog.bundled.url(for:asset.symbol),asset.symbol)
            XCTAssertEqual(image.lastPathComponent,asset.file,asset.symbol)
            let bytes=try Data(contentsOf:image)
            let hash=SHA256.hash(data:bytes).map {String(format:"%02x",$0)}.joined()
            XCTAssertEqual(hash,asset.sha256,asset.symbol)
            let bitmap=try XCTUnwrap(NSBitmapImageRep(data:bytes),asset.symbol)
            XCTAssertEqual(bitmap.pixelsWide,512,asset.symbol)
            XCTAssertEqual(bitmap.pixelsHigh,512,asset.symbol)
        }
        XCTAssertEqual(BadgeCatalog.bundled.url(for:"SPACEX")?.lastPathComponent,"badge_spacex_mark.png")
    }
    func testBundledSecurityAndCybersecurityArtwork() throws {
        let catalog=BadgeCatalog.bundled
        for symbol in ["NET","CRWD","PANW","CHKP","S","TENB","CFLT","DDOG","300188"] {
            let url=try XCTUnwrap(catalog.url(for:symbol),symbol)
            XCTAssertNotNil(NSImage(contentsOf:url),symbol)
        }
        XCTAssertEqual(catalog.url(for:" nio ")?.lastPathComponent,"stock_hk09866.png")
        XCTAssertEqual(catalog.url(for:"BRK-A")?.lastPathComponent,"tv_brk_b.png")
        XCTAssertNil(catalog.url(for:"UNKNOWN-NONEXISTENT"))
    }

    func testEveryIssuerHasBundledArtwork() throws {
        let catalog=BadgeCatalog.bundled
        for (ticker,issuer) in BadgeCatalog.issuers {
            let url=try XCTUnwrap(catalog.url(for:ticker),ticker)
            XCTAssertEqual(url.lastPathComponent,"tv_issuer_\(issuer).png",ticker)
            XCTAssertNotNil(NSImage(contentsOf:url),ticker)
        }
    }

    func testDirectArtworkPrecedesIssuerAndAlias() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        for name in ["tv_qqq.png","tv_issuer_invesco.png","stock_qqq.png",
                     "tv_brk_b.png","stock_hk09866.png"] {
            try Data().write(to:dir.appendingPathComponent(name))
        }
        let catalog=BadgeCatalog(directory:dir)
        XCTAssertEqual(catalog.url(for:"QQQ")?.lastPathComponent,"tv_qqq.png")
        XCTAssertEqual(catalog.url(for:"QQQM")?.lastPathComponent,"tv_issuer_invesco.png")
        XCTAssertEqual(catalog.url(for:"BRK-A")?.lastPathComponent,"tv_brk_b.png")
        XCTAssertEqual(catalog.url(for:"NIO")?.lastPathComponent,"stock_hk09866.png")
    }

    @MainActor func testHeatmapPreparesAliasesAndIssuerImages() async {
        let images=HeatmapBadgeImages.shared
        XCTAssertTrue(images.hasImage("BRK-A"))
        XCTAssertTrue(images.hasImage("CIBR"))
        await images.prepare(["BRK-A","CIBR","NET"])
        XCTAssertNotNil(images.image("BRK-A"))
        XCTAssertNotNil(images.image("CIBR"))
        XCTAssertNotNil(images.image("NET"))
        XCTAssertFalse(images.hasImage("UNKNOWN-NONEXISTENT"))
    }
    func testLedgerCanUseAndroidRenderedSecurityArtwork() throws {
        for symbol in ["AAPL","NVDA","QQQ","CIBR","CRWD","300188"] {
            let url=try XCTUnwrap(HeatmapBadgeArtwork.url(for:symbol),symbol)
            XCTAssertNotNil(NSImage(contentsOf:url),symbol)
            XCTAssertNotNil(BadgeCache.shared.image(symbol,heatmap:true),symbol)
        }
    }
    func testShareMedallionsUseOriginalFullBleedSourcesWhenAvailable() {
        XCTAssertTrue(ShareSecurityBadge.fullBleedSource("NVDA"))
        XCTAssertTrue(ShareSecurityBadge.fullBleedSource("CIBR"))
        XCTAssertFalse(ShareSecurityBadge.fullBleedSource("SPACEX"))
        XCTAssertFalse(ShareSecurityBadge.fullBleedSource("UNKNOWN-NONEXISTENT"))
    }
}
