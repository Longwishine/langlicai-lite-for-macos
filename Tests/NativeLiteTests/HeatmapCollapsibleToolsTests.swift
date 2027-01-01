import XCTest
import SwiftUI
@testable import NativeLite

final class HeatmapCollapsibleToolsTests:XCTestCase {
    func testHitAreaMatchesVisibleToolbarAndStaysAtTopTrailing() {
        let size=CGSize(width:800,height:500)
        let compact=HeatmapToolsLayout.hitRect(in:size,expanded:false,zoomed:true)
        let open=HeatmapToolsLayout.hitRect(in:size,expanded:true,zoomed:false)
        let zoomed=HeatmapToolsLayout.hitRect(in:size,expanded:true,zoomed:true)
        XCTAssertEqual(compact,CGRect(x:744,y:8,width:48,height:42))
        XCTAssertEqual(open.width,162)
        XCTAssertEqual(zoomed.width,200)
        XCTAssertEqual(compact.maxX,open.maxX)
        XCTAssertEqual(open.maxX,zoomed.maxX)
        XCTAssertTrue(zoomed.contains(CGPoint(x:compact.midX,y:compact.midY)))
        XCTAssertFalse(compact.contains(CGPoint(x:open.minX+1,y:open.midY)))
        XCTAssertEqual(HeatmapToolsLayout.hitRect(in:.zero,expanded:true,zoomed:true).width,0)
    }
    func testHoverAcrossExpandedAreaDoesNotToggleAndExitCollapses() {
        var state=HeatmapToolsDisclosure()
        XCTAssertFalse(state.expanded)
        state.hover(true)
        XCTAssertTrue(state.expanded)
        state.hover(true)
        XCTAssertTrue(state.expanded)
        state.hover(false)
        XCTAssertFalse(state.expanded)
    }
    func testExplicitActivationWorksWithoutHoverAndCanSuppressHover() {
        var state=HeatmapToolsDisclosure()
        state.toggle()
        XCTAssertTrue(state.expanded)
        state.toggle()
        XCTAssertFalse(state.expanded)
        state.hover(true)
        state.toggle()
        XCTAssertFalse(state.expanded)
        state.hover(true)
        XCTAssertFalse(state.expanded)
        state.hover(false)
        state.hover(true)
        XCTAssertTrue(state.expanded)
        state.hover(false)
        XCTAssertFalse(state.expanded)
    }
}
