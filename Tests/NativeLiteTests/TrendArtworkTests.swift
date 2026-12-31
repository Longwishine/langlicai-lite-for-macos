import XCTest
import SwiftUI
@testable import NativeLite

final class TrendArtworkTests:XCTestCase {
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
}
