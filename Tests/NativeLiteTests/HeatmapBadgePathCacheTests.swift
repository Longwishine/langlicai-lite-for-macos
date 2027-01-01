import XCTest
@testable import NativeLite

final class HeatmapBadgePathCacheTests:XCTestCase {
    func testCachesNormalizedHitsAndMisses() {
        var cache=HeatmapBadgePathCache(), calls:[String]=[]
        func resolve(_ symbol:String) -> URL? {
            calls.append(symbol)
            return symbol=="AAPL" ? URL(fileURLWithPath:"/tmp/AAPL.png") : nil
        }
        XCTAssertEqual(cache.url(for:" aapl ",resolve:resolve),cache.url(for:"AAPL",resolve:resolve))
        XCTAssertNil(cache.url(for:"missing",resolve:resolve))
        XCTAssertNil(cache.url(for:" MISSING ",resolve:resolve))
        XCTAssertEqual(calls,["AAPL","MISSING"])
    }
    func testBoundedCacheResolvesAgainAfterEviction() {
        var cache=HeatmapBadgePathCache(limit:2), calls=0
        func resolve(_ symbol:String) -> URL? { calls+=1; return nil }
        _=cache.url(for:"A",resolve:resolve)
        _=cache.url(for:"B",resolve:resolve)
        _=cache.url(for:"C",resolve:resolve)
        _=cache.url(for:"A",resolve:resolve)
        XCTAssertEqual(calls,4)
    }
    func testMarketRedrawsResolveEachBadgeOnce() {
        var cache=HeatmapBadgePathCache(), lookups=0
        let symbols=CatalogStock.us.map(\.id)
        func resolve(_ symbol:String) -> URL? { lookups+=1; return HeatmapBadgeArtwork.url(for:symbol) }
        let first=symbols.map {cache.url(for:$0,resolve:resolve)}
        for _ in 0..<10 {
            XCTAssertEqual(symbols.map {cache.url(for:$0,resolve:resolve)},first)
        }
        XCTAssertEqual(lookups,Set(symbols.map(BadgeCatalog.normalized)).count)
    }
    func testBadgePathLookupBenchmark() throws {
        guard ProcessInfo.processInfo.environment["HEATMAP_PERF"]=="1" else { throw XCTSkip("Opt-in benchmark") }
        let symbols=CatalogStock.us.map(\.id)
        let start=CFAbsoluteTimeGetCurrent()
        let direct=(0..<5).map {_ in symbols.map(HeatmapBadgeArtwork.url(for:))}
        let directMs=(CFAbsoluteTimeGetCurrent()-start)*1000
        var cache=HeatmapBadgePathCache()
        let cachedStart=CFAbsoluteTimeGetCurrent()
        let cached=(0..<5).map {_ in symbols.map {cache.url(for:$0,resolve:HeatmapBadgeArtwork.url(for:))}}
        let cachedMs=(CFAbsoluteTimeGetCurrent()-cachedStart)*1000
        XCTAssertEqual(direct,cached)
        print("HEATMAP_BADGE_PATHS count=\(symbols.count) passes=5 direct_ms=\(directMs) cached_ms=\(cachedMs)")
    }
}
