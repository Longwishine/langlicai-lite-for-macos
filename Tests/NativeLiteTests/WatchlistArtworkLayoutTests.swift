import XCTest
import SwiftUI
@testable import NativeLite

final class WatchlistArtworkLayoutTests:XCTestCase {
    func testHeaderBadgeFollowsMeasuredTitleAndStaysInsideArtwork() throws {
        let title="自选清单 · 加入至今平均涨跌"
        XCTAssertNil(WatchlistShareHeaderLayout(title:title,filter:"全部").badge)
        let layout=WatchlistShareHeaderLayout(title:title,filter:"仅持仓")
        let badge=try XCTUnwrap(layout.badge)
        XCTAssertEqual(badge.minX,72+ShareCanvas.textWidth(title,size:28,bold:true)+16,accuracy:0.01)
        XCTAssertEqual(badge.height,32)
        XCTAssertLessThanOrEqual(badge.maxX,1008.001)
        let long=WatchlistShareHeaderLayout(title:String(repeating:"长标题",count:40),filter:"未持仓")
        XCTAssertLessThanOrEqual(try XCTUnwrap(long.badge).maxX,1008.001)
    }
    func testRateFormattingMatchesAndroidAtZeroAndMissingValues() {
        XCTAssertEqual(WatchlistArtwork.formattedRate(0),"0.00%")
        XCTAssertEqual(WatchlistArtwork.formattedRate(1.25),"+1.25%")
        XCTAssertEqual(WatchlistArtwork.formattedRate(-1.25),"−1.25%")
        XCTAssertEqual(WatchlistArtwork.formattedRate(.nan),"—")
    }
    func testRawReturnsDriveRankingAndKeepSubDisplayPrecision() throws {
        let tiny=try XCTUnwrap(WatchlistShareComparison.rate(price:Decimal(string:"100.004"),base:100,sinceAdded:true))
        let smaller=try XCTUnwrap(WatchlistShareComparison.rate(price:Decimal(string:"100.001"),base:100,sinceAdded:true))
        let first=WatchArtworkRow(symbol:"A",name:"A",value:"+0.00%",price:nil,positive:true,held:false,rawRate:tiny)
        let second=WatchArtworkRow(symbol:"B",name:"B",value:"+0.00%",price:nil,positive:true,held:false,rawRate:smaller)
        XCTAssertGreaterThan(try XCTUnwrap(first.rate),try XCTUnwrap(second.rate))
        XCTAssertEqual(WatchlistArtwork.formattedDecimalRate(tiny),"+0.00%")
        XCTAssertEqual(WatchlistArtwork.formattedDecimalRate(Decimal(string:"1.005")!),"+1.01%")
        XCTAssertEqual(WatchlistArtwork.formattedDecimalRate(Decimal(string:"-1.005")!),"−1.01%")
    }
    func testSessionReturnUsesAndroidFourDecimalPrecision() throws {
        let price=try XCTUnwrap(Decimal(string:"100.000049"))
        XCTAssertEqual(WatchlistShareComparison.rate(price:price,base:100,sinceAdded:false),Decimal.zero)
        XCTAssertEqual(WatchlistShareComparison.rate(price:price,base:100,sinceAdded:true),Decimal(string:"0.000049"))
        XCTAssertNil(WatchlistShareComparison.rate(price:100,base:0,sinceAdded:true))
    }
    @MainActor func testMetadataLayoutsRenderForSingleAndGridLedgers() throws {
        let rows=(0..<8).map { i in
            WatchArtworkRow(symbol:"T\(i)",name:"标的 \(i)",value:i==0 ? "0.00%" : "+1.25%",
                price:"$110.00",positive:i>0,held:i==0,refLabel:"开仓价",reference:"$100.00",
                daysLabel:"3天",sessionLabel:"夜盘")
        }
        for count in [3,8] {
            let artwork=WatchlistArtwork(rows:Array(rows.prefix(count)),sinceAdded:true,filter:"仅持仓",dark:true,sample:true)
            let renderer=ImageRenderer(content:artwork)
            renderer.scale=1
            let image=try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width,540)
            XCTAssertEqual(CGFloat(image.height),artwork.estimatedHeight,accuracy:1)
        }
    }
}
