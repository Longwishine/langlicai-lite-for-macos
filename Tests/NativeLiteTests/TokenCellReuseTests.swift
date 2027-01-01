import XCTest
@testable import NativeLite

final class TokenCellReuseTests:XCTestCase {
    func testRotatesOnlyForAdjacentSlots() {
        let old=["A","B","C","D"]
        XCTAssertEqual(TokenCellReuse.rotation(previous:old,next:["B","C","D","E"]),1)
        XCTAssertEqual(TokenCellReuse.rotation(previous:old,next:["Z","A","B","C"]),-1)
        XCTAssertEqual(TokenCellReuse.rotation(previous:old,next:old),0)
        XCTAssertEqual(TokenCellReuse.rotation(previous:old,next:["X","Y","Z","Q"]),0)
        XCTAssertEqual(TokenCellReuse.rotation(previous:old,next:["A"]),0)
    }
}
