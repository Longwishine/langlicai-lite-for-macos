import XCTest
import SwiftUI
@testable import NativeLite

final class HoldingShareTests:XCTestCase {
    func testAllHoldingsAreIncludedAndMissingNamesResolve() {
        XCTAssertEqual(HoldingShareLayout.visibleCount(150),150)
        let p=Position(symbol:"AAPL",name:"",currency:.usd,shares:1,cost:100)
        let q=Quote(symbol:"AAPL",name:"AAPL",price:110,previousClose:nil,sourceTime:Date(),fetchedAt:Date())
        let row=HoldingShareAnalysis.rows([p],quotes:["AAPL":q],fx:nil).first
        XCTAssertNotNil(row?.name)
        XCTAssertNotEqual(row?.name,"")
        XCTAssertLessThanOrEqual(HoldingShareLayout.scale(height:10000)*10000,16000)
    }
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
        XCTAssertNil(HoldingShareAnalysis.rows(positions,quotes:quotes,fx:nil).first {$0.position.symbol=="600519"}?.value)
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
    func testSameCurrencyDoesNotRequireFX() {
        let now=Date()
        let p=Position(symbol:"510300",name:"沪深300ETF",currency:.cny,shares:10,cost:40)
        let q=Quote(symbol:"510300",name:"沪深300ETF",price:5,previousClose:4,sourceTime:now,fetchedAt:now)
        let rows=HoldingShareAnalysis.rows([p],quotes:[p.symbol:q],fx:nil,currency:.cny)
        XCTAssertEqual(rows.first?.value,50)
        XCTAssertEqual(rows.first?.cost,40)
        XCTAssertEqual(rows.first?.rate,25)
        XCTAssertEqual(HoldingShareAnalysis.summary(rows).pnl,10)
    }

    func testMissingBasisHasNoShareWeight() {
        let now=Date()
        let p=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:180)
        let q=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:nil,sourceTime:now,fetchedAt:now)
        let rows=HoldingShareAnalysis.rows([p],quotes:[p.symbol:q],fx:nil,currency:.usd,intraday:true)
        XCTAssertEqual(rows.first?.value,220)
        XCTAssertNil(rows.first?.weight)
        XCTAssertNil(HoldingShareAnalysis.summary(rows).rate)
        XCTAssertEqual(HoldingShareAnalysis.summary(rows).missing,1)
    }

    func testSingleHoldingNativeRateDoesNotRequireDisplayFX() {
        let now=Date()
        let p=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:180)
        let q=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,sourceTime:now,fetchedAt:now)
        let row=HoldingShareAnalysis.rows([p],quotes:[p.symbol:q],fx:nil,currency:.cny).first
        XCTAssertNotNil(row?.nativeRate)
        XCTAssertNil(row?.rate)
        XCTAssertNil(row?.weight)
    }

    func testSelectedCurrencyRankingAndPartialFX() {
        let now=Date()
        let positions=[
            Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:1,cost:10),
            Position(symbol:"510300",name:"沪深300ETF",currency:.cny,shares:1,cost:10)
        ]
        let quotes=[
            "AAPL":Quote(symbol:"AAPL",name:"Apple",price:2,previousClose:1,sourceTime:now,fetchedAt:now),
            "510300":Quote(symbol:"510300",name:"沪深300ETF",price:20,previousClose:10,sourceTime:now,fetchedAt:now)
        ]
        let rows=HoldingShareAnalysis.rows(positions,quotes:quotes,fx:FX(cny:7,hkd:0,sourceTime:now),currency:.cny)
        XCTAssertEqual(rows.map(\.position.symbol),["510300","AAPL"])
        XCTAssertEqual(rows[1].value,14)
        XCTAssertEqual(HoldingShareAnalysis.summary(rows).missing,0)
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
    @MainActor func testSingleAndGridArtworkRenderAtBothAmountSettings() throws {
        let symbols=["AAPL","MSFT","NVDA","AMZN","GOOGL","MU","AMD","QCOM"]
        let now=Date()
        let positions=symbols.enumerated().map { i,s in
            Position(symbol:s,name:"Long issuer name "+s,currency:.usd,shares:Decimal(10-i),cost:Decimal((10-i)*100))
        }
        let quotes=Dictionary(uniqueKeysWithValues:symbols.map {
            ($0,Quote(symbol:$0,name:$0,price:110,previousClose:105,sourceTime:now,fetchedAt:now))
        })
        for count in [1,6,7,8] {
            for amounts in [false,true] {
                let artwork=HoldingsArtwork(positions:Array(positions.prefix(count)),quotes:quotes,fx:nil,
                    currency:.usd,showAmounts:amounts,dark:true,sample:true)
                let image=try XCTUnwrap(ImageRenderer(content:artwork).cgImage)
                XCTAssertEqual(image.width,540)
                XCTAssertGreaterThan(image.height,400)
            }
        }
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
