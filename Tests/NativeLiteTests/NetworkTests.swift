import XCTest
@testable import NativeLite
final class NetworkTests: XCTestCase {
    func testPublicQQQWeekendQuote() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let now=Date()
        guard WeekendMarket.context(now:now) != nil else { throw XCTSkip("当前不在美股周末休市窗口") }
        let quotes=try await MarketService.quotes(["QQQ"])
        let closes=WeekendMarket.closes(symbols:["QQQ"],quotes:quotes,now:Date())
        XCTAssertNotNil(closes["QQQ"],"缺少最近交易日收盘参考")
        let marks=await WeekendMarket.fetch(closes,now:Date())
        let mark=try XCTUnwrap(marks["QQQ"],"公开行情源未返回有效的 QQQ 周末标记价")
        XCTAssertGreaterThan(mark.price,0)
        XCTAssertFalse(mark.source.isEmpty)
        let posts=await WeekendMarket.fetchPosts(quotes:quotes.filter {$0.key=="QQQ"},now:Date())
        let post=try XCTUnwrap(posts["QQQ"],"公开行情源未返回有效的 QQQ 盘后快照")
        XCTAssertEqual(post.phase,.post)
        XCTAssertGreaterThan(post.quote.price,0)
        XCTAssertLessThanOrEqual(post.quote.sourceTime,Date())
        print("公开 QQQ 周末来源 \(mark.source)")
    }
    func testPublicStockCandlePeriods() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        for (symbol,periods) in [("AAPL",["day","week","month","season","year"]),
                                 ("600000",["day","week","month","m1","m5","m15","m30","m60","m120"])] {
            for period in periods {
                let bars=await PortfolioHistory.candles(symbol,period:period)
                XCTAssertGreaterThan(bars.count,1,"\(symbol) \(period)")
                XCTAssertEqual(bars.map(\.date),bars.map(\.date).sorted(),"\(symbol) \(period)")
                XCTAssertTrue(bars.allSatisfy {$0.low>0 && $0.low<=min($0.open,$0.close) &&
                    $0.high>=max($0.open,$0.close) && $0.high.isFinite},"\(symbol) \(period)")
                print("公开个股周期 \(symbol) \(period) · \(bars.count) 根")
            }
        }
    }
    func testPublicMixedMarketPortfolioCharts() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let fx=try await MarketService.fx()
        let positions=[
            Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:400),
            Position(symbol:"HK00700",name:"腾讯",currency:.hkd,shares:10,cost:3000),
            Position(symbol:"600000",name:"浦发银行",currency:.cny,shares:100,cost:1000)
        ]
        for period in ["5m","1h","1d","5d","day","week","month"] {
            let bars=await PortfolioHistory.portfolio(positions,cash:[.usd:100,.hkd:200,.cny:300],fx:fx,period:period)
            XCTAssertGreaterThan(bars.count,1,period)
            XCTAssertTrue(bars.allSatisfy {$0.low>0 && $0.low<=min($0.open,$0.close) &&
                $0.high>=max($0.open,$0.close) && $0.high.isFinite},period)
            print("公开跨市场组合周期 \(period) · \(bars.count) 点")
        }
    }
    func testPublicPortfolioChartPeriods() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let position=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:400)
        for period in ["5m","1h","1d","5d","day","week","month"] {
            let bars=await PortfolioHistory.portfolio([position],cash:[.usd:100],fx:nil,period:period)
            XCTAssertGreaterThan(bars.count,1,period)
            XCTAssertTrue(bars.allSatisfy {
                $0.low>0 && $0.low<=min($0.open,$0.close) &&
                $0.high>=max($0.open,$0.close) && $0.high.isFinite
            },period)
            XCTAssertEqual(bars.map(\.date),bars.map(\.date).sorted(),period)
            print("公开组合周期 \(period) · \(bars.count) 点")
        }
    }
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
