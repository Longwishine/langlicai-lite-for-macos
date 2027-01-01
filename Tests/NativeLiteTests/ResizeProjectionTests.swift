import XCTest
@testable import NativeLite

final class ResizeProjectionTests:XCTestCase {
    func testLogicalHitAndPanFollowResizedViewport() {
        let scale=ResizeProjection.scale(from:CGSize(width:400,height:300),to:CGSize(width:800,height:450))
        XCTAssertEqual(scale,CGSize(width:2,height:1.5))
        XCTAssertEqual(ResizeProjection.logicalPoint(CGPoint(x:120,y:90),scale:scale),CGPoint(x:60,y:60))
        XCTAssertEqual(ResizeProjection.logicalPan(CGSize(width:-80,height:-45),scale:scale),
                       CGSize(width:-40,height:-30))
    }
    func testEmptyViewportDoesNotDivideByZero() {
        XCTAssertEqual(ResizeProjection.scale(from:.zero,to:CGSize(width:100,height:100)),
                       CGSize(width:1,height:1))
    }
    func testIntradayAxisDensityTracksAvailablePlotWidth() {
        XCTAssertEqual(FinancialAxisDensity.intradayTickCount(width:320),3)
        XCTAssertEqual(FinancialAxisDensity.intradayTickCount(width:619),3)
        XCTAssertEqual(FinancialAxisDensity.intradayTickCount(width:620),5)
        XCTAssertEqual(FinancialAxisDensity.intradayTickCount(width:900),7)
    }
}
