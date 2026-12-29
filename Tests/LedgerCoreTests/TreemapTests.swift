import CoreGraphics
import Foundation
import LedgerCore
import XCTest

final class TreemapTests: XCTestCase {
    func testSquarifiedAreasFillBoundsAndPreserveInputOrder() {
        let bounds = CGRect(x: 10, y: 20, width: 120, height: 60)
        let boxes = Treemap.layout([1, 3, 2], in: bounds)
        XCTAssertEqual(boxes.count, 3)
        for (box, weight) in zip(boxes, [1.0, 3.0, 2.0]) {
            XCTAssertTrue(bounds.contains(box))
            XCTAssertEqual(box.width * box.height, 1200 * weight, accuracy: 0.001)
        }
        XCTAssertEqual(boxes.reduce(0) { $0 + $1.width * $1.height }, bounds.width * bounds.height, accuracy: 0.001)
    }
}
