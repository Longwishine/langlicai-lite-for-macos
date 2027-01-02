import XCTest
import SwiftUI
@testable import NativeLite

final class RealizedArtworkLayoutTests:XCTestCase {
    func testSettlementOrbitAndCoinMatchAndroidCanvas() {
        XCTAssertEqual(RealizedArtworkLayout.settlementOrbit,CGPoint(x:540,y:825))
        XCTAssertEqual(RealizedArtworkLayout.settlementCoin,CGPoint(x:535,y:815))
        XCTAssertEqual(RealizedArtworkLayout.settlementCoinDiameter,520)
    }
    @MainActor func testSettlementAndSummaryRenderAtExportSize() throws {
        let sale=Sale(id:UUID(),symbol:"AAPL",name:"Apple",currency:.usd,date:Date(),shares:2,
                      pnl:20,releasedCost:200,proceeds:220,price:110)
        for dark in [false,true] {
            for settlement in [nil,sale] {
                let art=RealizedArtwork(title:"Apple · AAPL",currency:.usd,net:20,gain:20,loss:0,
                    wins:1,losses:0,showAmounts:true,dark:dark,settlement:settlement)
                let renderer=ImageRenderer(content:art)
                renderer.scale=2
                let image=try XCTUnwrap(renderer.cgImage)
                XCTAssertEqual(image.width,1080)
                XCTAssertEqual(image.height,1920)
            }
        }
    }
}
