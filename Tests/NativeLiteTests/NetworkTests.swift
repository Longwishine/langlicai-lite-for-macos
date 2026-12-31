import XCTest
@testable import NativeLite
final class NetworkTests: XCTestCase {
    func testPublicFeeds() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else { throw XCTSkip("需显式启用公网测试") }
        async let quotes=MarketService.quotes(["AAPL"])
        async let fx=MarketService.fx()
        async let indices=MarketService.indices()
        async let news=MarketService.news(symbols:[])
        let (q,f,i,n)=try await (quotes,fx,indices,news)
        XCTAssertNotNil(q["AAPL"]); XCTAssertGreaterThan(f.cny,0)
        XCTAssertFalse(i.isEmpty); XCTAssertFalse(n.isEmpty)
        let bars=await PortfolioHistory.candles("AAPL",period:"day")
        XCTAssertGreaterThan(bars.count,20)
        let minutes=await PortfolioHistory.minutes("AAPL",five:false)
        XCTAssertGreaterThan(minutes.count,10)
        print("公开数据验证：报价 \(q.count)，指数 \(i.count)，新闻 \(n.count)，日K \(bars.count)")
    }
}
