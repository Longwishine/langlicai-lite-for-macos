import XCTest
@testable import NativeLite

final class NewsKeywordParityTests:XCTestCase {
    private struct Case:Decodable {
        let word:String
        let text:String
        let matches:Bool
    }
    func testAndroidKeywordBoundaryFixtures() throws {
        let url=try XCTUnwrap(Bundle.module.url(forResource:"news-keywords",withExtension:"json",subdirectory:"Fixtures"))
        let cases=try JSONDecoder().decode([Case].self,from:Data(contentsOf:url))
        XCTAssertGreaterThan(cases.count,20)
        for item in cases {
            XCTAssertEqual(NewsMatcher(words:[item.word]).matches(item.text),item.matches,"\(item.word): \(item.text)")
        }
    }
    func testHoldingAliasesAndSuppressedCustomWords() {
        let apple=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:1,cost:1)
        let qqq=Position(symbol:"QQQ",name:"Invesco",currency:.usd,shares:1,cost:1)
        XCTAssertTrue(NewsPreferences.words(apple).contains("Apple"))
        XCTAssertTrue(NewsPreferences.words(qqq).contains("纳斯达克100ETF"))
        var prefs=NewsPreferences()
        prefs.suppressed=["apple"]
        XCTAssertFalse(prefs.matcher(positions:[apple]).matches("Apple earnings"))
        prefs.custom=["Apple"]
        XCTAssertTrue(prefs.matcher(positions:[apple]).matches("Apple earnings"))
    }
}
