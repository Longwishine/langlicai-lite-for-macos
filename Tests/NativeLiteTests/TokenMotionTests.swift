import XCTest
@testable import NativeLite

final class TokenMotionTests:XCTestCase {
    func testAndroidMarqueeCadenceAndDirection() {
        let forward=TokenMotion.segment(elapsed:2.5,reverse:false,count:4)
        XCTAssertEqual(forward.index,0)
        XCTAssertEqual(forward.offset,37,accuracy:0.0001)
        let reverse=TokenMotion.segment(elapsed:2.5,reverse:true,count:4)
        XCTAssertEqual(reverse.index,3)
        XCTAssertEqual(reverse.offset,37,accuracy:0.0001)
        let next=TokenMotion.segment(elapsed:5,reverse:false,count:4)
        XCTAssertEqual(next.index,1); XCTAssertEqual(next.offset,0,accuracy:0.0001)
        let wrap=TokenMotion.segment(elapsed:20,reverse:true,count:4)
        XCTAssertEqual(wrap.index,3); XCTAssertEqual(wrap.offset,74,accuracy:0.0001)
        XCTAssertEqual(reverse.duration,2.5,accuracy:0.0001)
        XCTAssertEqual(TokenMotion.segment(elapsed:1,reverse:true,count:0).index,0)
    }
}
