import XCTest
@testable import NativeLite

final class FinancialHoverGateTests:XCTestCase {
    func testStationaryEntryDoesNotShowTooltip() {
        let gate=FinancialHoverGate()
        XCTAssertFalse(gate.moved(to:CGPoint(x:100,y:50)))
        XCTAssertFalse(gate.moved(to:CGPoint(x:100,y:50)))
        XCTAssertFalse(gate.moved(to:CGPoint(x:100.4,y:50)))
        XCTAssertTrue(gate.moved(to:CGPoint(x:102,y:50)))
        gate.reset()
        XCTAssertFalse(gate.moved(to:CGPoint(x:120,y:50)))
        XCTAssertTrue(gate.moved(to:CGPoint(x:120,y:52)))
    }
}
