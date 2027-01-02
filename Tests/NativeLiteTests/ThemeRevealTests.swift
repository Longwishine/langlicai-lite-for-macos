import XCTest
@testable import NativeLite

final class ThemeRevealTests:XCTestCase {
    func testOriginAndRadiusCoverEveryCorner() {
        let size=CGSize(width:800,height:600)
        let point=ThemeRevealGeometry.origin(CGPoint(x:-20,y:700),in:size)
        XCTAssertEqual(point,CGPoint(x:0,y:600))
        let dimensions=ThemeRevealGeometry.dimensions(origin:point,size:size)
        XCTAssertEqual(dimensions.radius,1000,accuracy:0.001)
        XCTAssertEqual(dimensions.feather,160,accuracy:0.001)
        XCTAssertEqual(ThemeRevealGeometry.origin(CGPoint(x:CGFloat.nan,y:0),in:size),CGPoint(x:400,y:300))
    }
    func testRevealProgressIsMonotonicAndFinishes() {
        let values=(0...100).map {ThemeRevealGeometry.progress(Double($0)/100)}
        XCTAssertEqual(values.first ?? -1,0,accuracy:0.0001)
        XCTAssertEqual(values.last ?? -1,1,accuracy:0.0001)
        XCTAssertTrue(zip(values,values.dropFirst()).allSatisfy {$0 <= $1})
        XCTAssertGreaterThan(values[50],0.8)
    }
}
