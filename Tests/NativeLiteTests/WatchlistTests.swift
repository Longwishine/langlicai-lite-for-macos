import XCTest
@testable import NativeLite

final class WatchlistTests:XCTestCase {
    func testFilteredReorderPreservesHiddenSlots() {
        let all=["A","B","C","D","E"]
        XCTAssertEqual(WatchlistOrdering.apply(all,visible:["E","A","C"]),["E","B","A","D","C"])
        XCTAssertEqual(WatchlistOrdering.apply(all,visible:["A","A"]),all)
        XCTAssertEqual(WatchlistOrdering.apply(all,visible:["A","X"]),all)
        XCTAssertEqual(WatchlistOrdering.moved(["A","C","E"],from:"A",to:"E"),["C","E","A"])
    }
    func testLegacyPortfolioDecoding() throws {
        let data=Data(#"{"entries":[],"watchlist":["AAPL"],"quotes":{},"bookmarks":[],"samples":[]}"#.utf8)
        let saved=try JSONDecoder().decode(SavedPortfolio.self,from:data)
        XCTAssertEqual(saved.watchlist,["AAPL"])
        XCTAssertNil(saved.watchRecords)
        XCTAssertNil(saved.regularOnlyWatchlist)
    }
}
