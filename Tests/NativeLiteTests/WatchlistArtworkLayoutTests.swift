import XCTest
import SwiftUI
@testable import NativeLite

final class WatchlistArtworkLayoutTests:XCTestCase {
    func testRateFormattingMatchesAndroidAtZeroAndMissingValues() {
        XCTAssertEqual(WatchlistArtwork.formattedRate(0),"0.00%")
        XCTAssertEqual(WatchlistArtwork.formattedRate(1.25),"+1.25%")
        XCTAssertEqual(WatchlistArtwork.formattedRate(-1.25),"−1.25%")
        XCTAssertEqual(WatchlistArtwork.formattedRate(.nan),"—")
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
