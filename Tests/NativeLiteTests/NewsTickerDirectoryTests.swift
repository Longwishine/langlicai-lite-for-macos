import XCTest
@testable import NativeLite

final class NewsTickerDirectoryTests:XCTestCase {
    func testAliasesAndHeldPriority() {
        XCTAssertEqual(NewsTickerDirectory.tickers("中国建筑公布消息").first,"601668")
        XCTAssertEqual(NewsTickerDirectory.tickers("李宁公布消息").first,"HK02331")
        XCTAssertEqual(NewsTickerDirectory.tickers("谷歌与宁德时代公布消息").prefix(2).map {$0},["GOOG","300750"])
        let position=Position(symbol:"GOOGL",name:"Alphabet",currency:.usd,shares:1,cost:10)
        let matcher=NewsTickerDirectory.Matcher(positions:[position])
        XCTAssertEqual(matcher.tickers("谷歌与英伟达").first,"GOOGL")
    }
    func testBoundariesAndExplicitSymbols() {
        XCTAssertTrue(NewsTickerDirectory.tickers("AI technology is now available in business").isEmpty)
        XCTAssertEqual(NewsTickerDirectory.tickers("NASDAQ:ON 发布消息").first,"ON")
        XCTAssertEqual(NewsTickerDirectory.tickers("市场关注 $ZZZZZZ").first,"ZZZZZZ")
        XCTAssertEqual(NewsTickerDirectory.tickers("HK 700 与 300750").first,"HK00700")
    }
    func testLimitAndFallback() {
        XCTAssertEqual(NewsTickerDirectory.tickers("苹果 微软 英伟达 特斯拉").count,3)
        XCTAssertEqual(NewsTickerDirectory.tickers("普通新闻",fallback:"AAPL"),["AAPL"])
    }
}
