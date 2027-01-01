import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class TrendArtworkTests:XCTestCase {
    func testRelativeScaleUsesPercentageSpaceForNarrowLargeValues() {
        let base=1_000_000_000.0, high=base+100
        let scale=TrendArtworkScale(low:base,high:high,baseline:base,firstOpen:base,showAmounts:false)
        XCTAssertTrue(scale.relative)
        XCTAssertEqual(scale.value(high),0.00001,accuracy:0.000000001)
        XCTAssertEqual(scale.lower,-0.0000012,accuracy:0.000000001)
        XCTAssertEqual(scale.upper,0.0000112,accuracy:0.000000001)
        XCTAssertEqual(scale.fractionFromTop(high),0.12/1.24,accuracy:0.00001)
        XCTAssertEqual(scale.fractionFromTop(base),1.12/1.24,accuracy:0.00001)
        XCTAssertTrue(scale.contains(base))
        XCTAssertNil(scale.visibleCost(base+50))
    }
    func testAmountCostAndBaselineVisibility() {
        let scale=TrendArtworkScale(low:100,high:110,baseline:98,firstOpen:101,showAmounts:true)
        XCTAssertFalse(scale.relative)
        XCTAssertEqual(scale.base,98)
        XCTAssertFalse(scale.contains(scale.base))
        XCTAssertEqual(scale.visibleCost(105),105)
        XCTAssertNil(scale.visibleCost(120))
        XCTAssertNil(scale.visibleCost(.nan))
        XCTAssertEqual(scale.fractionFromTop(110),0.12/1.24,accuracy:0.00001)
        let fallback=TrendArtworkScale(low:100,high:110,baseline:.nan,firstOpen:101,showAmounts:false)
        XCTAssertEqual(fallback.base,101)
        XCTAssertEqual(fallback.value(101),0)
        XCTAssertTrue(fallback.contains(101))
    }
    func testPreviewAndNearest() {
        let now=Date(timeIntervalSince1970:1_700_000_000)
        let bars=PortfolioHistory.preview(totalUSD:10000,range:"5分钟",now:now)
        XCTAssertEqual(bars.count,61)
        XCTAssertEqual(bars.last?.date,now)
        XCTAssertEqual(PortfolioHistory.nearest(bars,to:now)?.date,now)
        XCTAssertEqual(PortfolioHistory.nearest(bars,to:now.addingTimeInterval(-301))?.date,bars.first?.date)
        XCTAssertNil(PortfolioHistory.nearest([],to:now))
        XCTAssertTrue(PortfolioHistory.preview(totalUSD:0,range:"全天").isEmpty)
        let falling=PortfolioHistory.preview(totalUSD:10000,range:"全天",now:now,change:-200)
        XCTAssertEqual(falling.first?.open ?? 0,10200,accuracy:0.0001)
        XCTAssertEqual(falling.last?.close ?? 0,10000,accuracy:0.0001)
    }
    @MainActor func testArtworkDimensions() async throws {
        let bars=PortfolioHistory.preview(totalUSD:10000,range:"全天")
        let renderer=ImageRenderer(content:TrendArtwork(bars:bars,range:"全天",rate:7,currency:.cny,
                                                          showAmounts:false,dark:true,sample:true))
        renderer.scale=2
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,1080)
        XCTAssertEqual(image.height,1920)
    }
    @MainActor func testIsolatedObservationIsVisibleInShareChart() throws {
        let calendar=ExchangeCalendar.calendar(.usd)
        let start=try XCTUnwrap(calendar.date(from:DateComponents(year:2026,month:6,day:1,hour:10)))
        let bars=[0,1,30,60,61].map { minute -> TrendBar in
            TrendBar(date:start.addingTimeInterval(Double(minute)*60),open:100,high:100,low:100,close:100)
        }
        let plot=FinancialPlot(bars:bars,range:.day,markets:[.usd])
        XCTAssertTrue(plot.startsSegment(2))
        let renderer=ImageRenderer(content:TrendArtworkPlot(plot:plot,candles:false,tint:.green,showAmounts:true)
            .frame(width:390,height:100).background(Color.black))
        renderer.scale=1
        let bitmap=NSBitmapImageRep(cgImage:try XCTUnwrap(renderer.cgImage))
        let x=Int(plot.fraction(2)*390)
        let color=try XCTUnwrap(bitmap.colorAt(x:x,y:50)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(color.greenComponent,color.redComponent+0.2)
    }
    @MainActor func testAllTrendArtworkExports() throws {
        let now=Date(timeIntervalSince1970:1_798_668_000)
        for range in ["5分钟","1小时","全天","5日","日K","周K","月K"] {
            let bars=PortfolioHistory.preview(totalUSD:10000,range:range,now:now)
            for showAmounts in [false,true] {
                let renderer=ImageRenderer(content:TrendArtwork(bars:bars,range:range,rate:7,currency:.cny,
                    showAmounts:showAmounts,dark:true,sample:true,markets:[.usd],cost:70000))
                renderer.scale=2
                let image=try XCTUnwrap(renderer.cgImage)
                XCTAssertEqual(image.width,1080)
                XCTAssertEqual(image.height,1920)
                if let directory=ProcessInfo.processInfo.environment["TREND_ART_PREVIEW"] {
                    let bitmap=NSBitmapImageRep(cgImage:image)
                    let png=try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
                    let name="trend-\(range)-\(showAmounts ? "amount" : "relative").png"
                    try png.write(to:URL(fileURLWithPath:directory).appendingPathComponent(name))
                }
            }
        }
    }
}
