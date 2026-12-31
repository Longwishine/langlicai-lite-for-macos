import XCTest
import SwiftUI
@testable import NativeLite

final class HoldingShareTests:XCTestCase {
    func testCrossCurrencyRankingAndMissingQuotes() {
        let now=Date()
        let positions=[
            Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:200),
            Position(symbol:"600519",name:"茅台",currency:.cny,shares:1,cost:700),
            Position(symbol:"MSFT",name:"Microsoft",currency:.usd,shares:1,cost:100)
        ]
        let quotes=[
            "AAPL":Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:99,sourceTime:now,fetchedAt:now),
            "600519":Quote(symbol:"600519",name:"茅台",price:2100,previousClose:2000,sourceTime:now,fetchedAt:now)
        ]
        let fx=FX(cny:7,hkd:8,sourceTime:now)
        let rows=HoldingShareAnalysis.rows(positions,quotes:quotes,fx:fx)
        XCTAssertEqual(rows.map(\.position.symbol),["600519","AAPL","MSFT"])
        XCTAssertEqual(rows.first?.rate,200)
        XCTAssertEqual(HoldingShareAnalysis.summary(rows).missing,1)
        XCTAssertNil(HoldingShareAnalysis.rows(positions,quotes:quotes,fx:nil).first {$0.position.symbol=="600519"}?.valueUSD)
    }
    func testIntradayShareUsesPreviousCloseAndTracksMissingBaseline() {
        let now=Date()
        let p=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:180)
        let q=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,sourceTime:now,fetchedAt:now)
        let total=HoldingShareAnalysis.rows([p],quotes:["AAPL":q],fx:nil)
        let daily=HoldingShareAnalysis.rows([p],quotes:["AAPL":q],fx:nil,intraday:true)
        XCTAssertEqual(total.first?.referencePrice,90)
        XCTAssertEqual(daily.first?.referencePrice,100)
        XCTAssertEqual(daily.first?.rate,10)
        var missing=q; missing.previousClose=nil
        let incomplete=HoldingShareAnalysis.rows([p],quotes:["AAPL":missing],fx:nil,intraday:true)
        XCTAssertNil(incomplete.first?.rate)
        XCTAssertEqual(HoldingShareAnalysis.summary(incomplete).missing,1)
    }
    @MainActor func testArtworkRendersWithoutAmounts() async throws {
        let now=Date(), p=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:200)
        let q=Quote(symbol:"AAPL",name:"Apple",price:120,previousClose:119,sourceTime:now,fetchedAt:now)
        let renderer=ImageRenderer(content:HoldingsArtwork(positions:[p],quotes:["AAPL":q],fx:nil,currency:.usd,
                                                           showAmounts:false,dark:true,sample:true))
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,540)
        XCTAssertGreaterThan(image.height,500)
    }
    @MainActor func testArtworkPreviewFixture() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_ARTWORK_OUTPUT"] else {
            throw XCTSkip("仅在显式生成合成预览时运行")
        }
        let symbols=["AAPL","MSFT","NVDA","AMZN","GOOGL","MU","AMD","QCOM","META","TSLA","JPM","V","COST","WMT","SPY","QQQ"]
        let now=Date()
        let positions=symbols.enumerated().map { i,s in
            Position(symbol:s,name:s,currency:.usd,shares:Decimal(20-i),cost:Decimal((20-i)*100))
        }
        let quotes=Dictionary(uniqueKeysWithValues:symbols.enumerated().map { i,s in
            (s,Quote(symbol:s,name:s,price:Decimal(95+i),previousClose:100,sourceTime:now,fetchedAt:now))
        })
        let renderer=ImageRenderer(content:HoldingsArtwork(positions:positions,quotes:quotes,fx:nil,currency:.usd,
                                                           showAmounts:false,dark:true,sample:true))
        let image=try XCTUnwrap(renderer.cgImage)
        let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
        try png.write(to:URL(fileURLWithPath:path))
    }
}
