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
    func testPriceAxisMeasuresActualLabelsAndCapsAtNarrowWidths() {
        let labels=["1,234,567.89","1,200,000.00","1,100,000.00"]
        let measured=labels.map(FinancialAxisDensity.labelWidth).max()!
        XCTAssertEqual(FinancialAxisDensity.axisWidth(labels:labels,availableWidth:800),
                       measured+10*TokenMotion.displayScale,accuracy:0.001)
        XCTAssertEqual(FinancialAxisDensity.axisWidth(labels:labels,availableWidth:100),38,accuracy:0.001)
        XCTAssertGreaterThan(FinancialAxisDensity.axisWidth(labels:labels,availableWidth:800),
                             FinancialAxisDensity.axisWidth(labels:["12.00"],availableWidth:800))
    }
}
