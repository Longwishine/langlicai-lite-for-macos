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
    func testMiddleAxisLabelRequiresRoomBetweenEndpoints() {
        XCTAssertFalse(FinancialAxisDensity.middleTickFits(plotWidth:95,firstLabelWidth:20))
        XCTAssertTrue(FinancialAxisDensity.middleTickFits(plotWidth:96,firstLabelWidth:20))
        let width=FinancialAxisDensity.labelWidth("09/30 09:30")
        XCTAssertGreaterThan(width,0)
        XCTAssertTrue(FinancialAxisDensity.middleTickFits(plotWidth:900,firstLabelWidth:width))
    }
}
