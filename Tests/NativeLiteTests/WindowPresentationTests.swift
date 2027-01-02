import XCTest
import SwiftUI
@testable import NativeLite

final class WindowPresentationTests:XCTestCase {
    func testChoiceHeightGrowsWithActionsAndClampsToWindow() {
        let three=WindowChoiceLayout.preferredHeight(actionCount:3)
        let five=WindowChoiceLayout.preferredHeight(actionCount:5)
        XCTAssertGreaterThan(five,three)
        XCTAssertGreaterThanOrEqual(five,CGFloat(340))
        XCTAssertGreaterThan(WindowChoiceLayout.preferredHeight(actionCount:5,hasMessage:true),five)
        XCTAssertEqual(WindowPresentationLayout.size(requested:CGSize(width:380,height:five),
            available:CGSize(width:320,height:240)),CGSize(width:296,height:216))
    }
    func testResponsiveSizeAndResize() {
        let requested=CGSize(width:520,height:640)
        XCTAssertEqual(WindowPresentationLayout.size(requested:requested,available:CGSize(width:320,height:480)),
                       CGSize(width:296,height:456))
        XCTAssertEqual(WindowPresentationLayout.size(requested:requested,available:CGSize(width:1000,height:800)),requested)
        XCTAssertEqual(WindowPresentationLayout.size(requested:requested,available:CGSize(width:1,height:1)),
                       CGSize(width:1,height:1))
    }

    @MainActor func testNestedDismissAndParentCleanup() {
        let coordinator=WindowPresentationCoordinator()
        let parent=UUID(), child=UUID(), grandchild=UUID(), sibling=UUID()
        var closed:[UUID]=[]
        func layer(_ id:UUID,_ parent:UUID?=nil) -> WindowLayer {
            WindowLayer(id:id,parent:parent,width:520,height:640,content:AnyView(EmptyView()),onClose:{closed.append(id)})
        }
        coordinator.present(layer(parent))
        coordinator.present(layer(child,parent))
        coordinator.present(layer(grandchild,child))
        coordinator.dismissTop()
        XCTAssertEqual(closed,[grandchild])
        XCTAssertEqual(coordinator.layers.map(\.id),[parent,child])
        coordinator.present(layer(sibling))
        coordinator.dismiss(parent)
        XCTAssertEqual(closed,[grandchild,child,parent])
        XCTAssertEqual(coordinator.layers.map(\.id),[sibling])
        coordinator.dismissTop()
        XCTAssertTrue(coordinator.layers.isEmpty)
        coordinator.dismiss(parent)
        XCTAssertEqual(closed,[grandchild,child,parent,sibling])
    }
}
