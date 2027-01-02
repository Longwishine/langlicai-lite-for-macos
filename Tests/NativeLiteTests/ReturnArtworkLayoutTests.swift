import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class ReturnArtworkLayoutTests:XCTestCase {
    func testAccountLogoMatchesAndroidSquareAndCenter() {
        let logo=ReturnArtworkLayout.accountLogo
        XCTAssertEqual(logo.width,logo.height)
        XCTAssertEqual(logo.minX*2,345)
        XCTAssertEqual(logo.minY*2,615)
        XCTAssertEqual(logo.width*2,390)
        XCTAssertEqual(logo.midX,270)
        XCTAssertEqual(logo.midY,405)
    }
    @MainActor func testAccountArtworkRendersAtExportSize() throws {
        let renderer=ImageRenderer(content:ReturnArtwork(title:"总资产",rate:"+1.23%",account:true,sample:true))
        renderer.scale=2
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,1080)
        XCTAssertEqual(image.height,1920)
    }
    @MainActor func testSinglePickArtworkRendersWithBothReturnPeriodsAndUnitPrices() throws {
        let secondary=try XCTUnwrap(WatchlistShareComparison.secondary(sinceAdded:true,price:110,reference:80,
            previousClose:100,held:false,session:"盘后"))
        for amount in [nil,secondary.value] as [String?] {
            let art=ReturnArtwork(title:"示例标的",rate:"+37.50%",symbol:"TEST",amount:amount,
                cost:"$80.00",price:"$110.00",rateTitle:"加入至今涨跌幅",amountLabel:secondary.label,
                sample:true,footerLabel:"MyPicks Watchlist",costLabel:"加入时价",sessionLabel:"盘后")
            let renderer=ImageRenderer(content:art)
            renderer.scale=2
            let image=try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width,1080)
            XCTAssertEqual(image.height,1920)
            if let dir=ProcessInfo.processInfo.environment["RETURN_ART_PREVIEW"] {
                let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
                try png.write(to:URL(fileURLWithPath:dir).appendingPathComponent(amount == nil ? "pick-prices.png" : "pick-comparison.png"))
            }
        }
    }
}
