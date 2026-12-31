import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class HoldingMarketArtworkTests:XCTestCase {
    func testHoldingLayoutKeepsAllOrdinaryPortfoliosAndBoundsExports() {
        XCTAssertEqual(HoldingShareLayout.visibleCount(20),20)
        XCTAssertEqual(HoldingShareLayout.visibleCount(120),120)
        XCTAssertEqual(HoldingShareLayout.visibleCount(121),120)
        for n in [1,6,7,20,120] {
            let h=HoldingShareLayout.height(count:n,hasStage:true,hasAmount:true,hasTail:false)
            let scale=HoldingShareLayout.scale(height:h)
            XCTAssertLessThanOrEqual(540*h*scale*scale,16_000_001)
            XCTAssertLessThanOrEqual(h*scale,16_000)
            XCTAssertLessThanOrEqual(scale,2)
        }
    }
    func testMarketWeatherUsesAllFreshOpenIndices() {
        let now=Date(timeIntervalSince1970:1_700_000_000)
        func index(_ id:String,_ status:String,_ age:Double) -> MarketIndex {
            MarketIndex(id:id,name:id,region:"america",value:"100",change:"1",status:status,
                        fetchedAt:now.addingTimeInterval(-age))
        }
        let indices=[index("open","open",120),index("stale","open",121),index("closed","close",1),
                     index("delayed","open-delayed",1),index("future","open",-1)]
        XCTAssertEqual(MarketShareData.weatherItems(indices,liveOnly:true,fetched:nil,now:now).map(\.id),["open"])
        XCTAssertEqual(MarketShareData.weatherItems(indices,liveOnly:false,fetched:nil,now:now).count,5)
        XCTAssertEqual(MarketShareData.scopeLabel("其他"),"澳洲")
        XCTAssertNil(MarketShareData.sign("NaN"))
        XCTAssertNil(MarketShareData.sign("—"))
        XCTAssertEqual(MarketShareData.sign("0"),0)
    }
    @MainActor func testMultiHoldingAndMarketArtworkRenderWithinBudget() throws {
        let now=Date(timeIntervalSince1970:1_700_000_000)
        let positions=(0..<20).map { i in
            Position(symbol:"TEST\(i)",name:"Test \(i)",currency:.usd,shares:10,cost:1000)
        }
        let quotes=Dictionary(uniqueKeysWithValues:positions.map { p in
            (p.symbol,Quote(symbol:p.symbol,name:p.name,price:110,previousClose:105,sourceTime:now,fetchedAt:now))
        })
        let holdings=HoldingsArtwork(positions:positions,quotes:quotes,fx:nil,currency:.usd,showAmounts:false,dark:true)
        let renderer=ImageRenderer(content:holdings)
        renderer.scale=1
        let image=try XCTUnwrap(renderer.nsImage)
        XCTAssertGreaterThan(image.size.height,700)
        XCTAssertLessThanOrEqual(image.size.height,4000)
        let indices=(0..<12).map { i in
            MarketIndex(id:"index\(i)",name:"指数\(i)",region:"america",value:"100",change:"1.2",
                        status:"open",location:"美国",fetchedAt:now)
        }
        let market=MarketIndicesArtwork(items:indices,dark:true,fetched:now,scope:"美洲",liveOnly:true,
                                        allIndices:indices,generated:now)
        let marketRenderer=ImageRenderer(content:market)
        marketRenderer.scale=market.exportScale
        let marketImage=try XCTUnwrap(marketRenderer.nsImage)
        let data=try XCTUnwrap(marketImage.tiffRepresentation)
        let bitmap=try XCTUnwrap(NSBitmapImageRep(data:data))
        XCTAssertLessThanOrEqual(bitmap.pixelsWide*bitmap.pixelsHigh,16_000_000)
    }
}
