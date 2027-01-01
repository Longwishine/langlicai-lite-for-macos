import XCTest
import SwiftUI
@testable import NativeLite

final class AndroidControlsLayoutTests:XCTestCase {
    func testTrendWidthsFollowAndroidWeightsAndFitContainer() {
        let widths=AndroidSegmentMetrics.widths(count:7,available:360,distribution:.trend)
        XCTAssertEqual(widths.count,7)
        XCTAssertEqual(widths.reduce(0,+)+2*AndroidSegmentMetrics.inset,360,accuracy:0.001)
        XCTAssertEqual(widths[0]/widths[2],1.12/0.94,accuracy:0.001)
        XCTAssertEqual(widths[0],widths[1],accuracy:0.001)
        XCTAssertEqual(widths[2],widths[6],accuracy:0.001)
    }
    func testEqualAndNarrowLayouts() {
        let widths=AndroidSegmentMetrics.widths(count:4,available:206,distribution:.equal)
        XCTAssertEqual(widths,[50,50,50,50])
        XCTAssertTrue(AndroidSegmentMetrics.widths(count:0,available:100,distribution:.trend).isEmpty)
        XCTAssertEqual(AndroidSegmentMetrics.widths(count:2,available:2,distribution:.equal),[0,0])
        XCTAssertEqual(AndroidSegmentMetrics.widths(count:2,available:.infinity,distribution:.equal),[0,0])
    }
    func testGlyphsStayInsideTheirDrawingBounds() {
        let rect=CGRect(x:10,y:20,width:22,height:22)
        for symbol in [AndroidControlSymbol.close,.expand,.collapse,.check,.down,.star,.list,.reload,.settings] {
            let bounds=symbol.path(in:rect).boundingRect
            XCTAssertFalse(bounds.isNull)
            XCTAssertTrue(rect.contains(bounds))
        }
    }
}
