import XCTest
@testable import NativeLite

final class HeatmapHoldingCatalogTests:XCTestCase {
    private func quote(_ name:String) -> Quote {
        Quote(symbol:"AAPL",name:name,price:100,previousClose:99,sourceTime:Date(),fetchedAt:Date())
    }
    func testNamesFollowPositionThenRegularThenPortfolioThenLocalCatalog() {
        var position=Position(symbol:"AAPL",name:"AAPL",currency:.usd,shares:1,cost:80)
        func name(_ regular:[String:Quote],_ portfolio:[String:Quote]) -> String {
            HeatmapHoldingCatalog.make(positions:[position],regular:regular,portfolio:portfolio).first!.name
        }
        position.name="自定义名称"
        XCTAssertEqual(name(["AAPL":quote("苹果")],["AAPL":quote("Apple")]),"自定义名称")
        position.name="AAPL"
        XCTAssertEqual(name(["AAPL":quote("苹果")],["AAPL":quote("Apple")]),"苹果")
        XCTAssertEqual(name(["AAPL":quote("AAPL")],["AAPL":quote("Apple")]),"Apple")
        XCTAssertNotEqual(name([:],[:]),"AAPL")
    }
}
