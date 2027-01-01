import XCTest
@testable import NativeLite

final class HeatmapSnapshotCacheTests:XCTestCase {
    private func key(scope:String="美股",period:String="1D",grouping:String="二级行业",
                     area:String="总市值",precise:Bool=true,route:[String]=[],
                     favorites:[String]=[],holdings:[HeatmapCatalogIdentity]=[]) -> HeatmapRenderSnapshotKey {
        HeatmapRenderSnapshotKey(scope:scope,period:period,grouping:grouping,area:area,precise:precise,
                                 route:route,favorites:favorites,holdings:holdings)
    }

    func testViewportChangesReuseSnapshotAndQuoteNotificationInvalidates() {
        let cache=HeatmapSnapshotCache<HeatmapRenderSnapshotKey,Int>()
        var builds=0
        func snapshot(_ key:HeatmapRenderSnapshotKey) -> Int {
            cache.value(for:key) { builds+=1; return builds }
        }
        XCTAssertEqual(snapshot(key()),1)
        // Viewport dimensions are deliberately absent from the cache key.
        for _ in 0..<100 { XCTAssertEqual(snapshot(key()),1) }
        cache.invalidate() // Quote book notification
        XCTAssertEqual(snapshot(key()),2)
    }

    func testFilterAndLayoutInputsInvalidateSnapshot() {
        let cache=HeatmapSnapshotCache<HeatmapRenderSnapshotKey,Int>()
        var builds=0
        let stock=CatalogStock(id:"AAPL",name:"Apple",group:"Technology")
        let renamed=CatalogStock(id:"AAPL",name:"Apple Inc.",group:"Technology")
        let keys=[key(),key(scope:"沪深"),key(period:"5D"),key(grouping:"一级行业"),
                  key(area:"成交额"),key(precise:false),key(route:["45"]),key(favorites:["AAPL"]),
                  key(holdings:[HeatmapCatalogIdentity(stock)]),key(holdings:[HeatmapCatalogIdentity(renamed)])]
        for input in keys {
            _=cache.value(for:input) { builds+=1; return builds }
        }
        XCTAssertEqual(builds,keys.count)
    }

    func testFXIdentityDetectsRateChangesEvenWithSameTimestamp() {
        let time=Date(timeIntervalSince1970:100)
        let original=FX(cny:7,hkd:8,sourceTime:time)
        let changed=FX(cny:7.2,hkd:8,sourceTime:time)
        XCTAssertEqual(HeatmapFXIdentity(original),HeatmapFXIdentity(original))
        XCTAssertNotEqual(HeatmapFXIdentity(original),HeatmapFXIdentity(changed))
        XCTAssertNotEqual(Optional(HeatmapFXIdentity(original)),nil)
    }

    func testFooterStatisticsKeepPriceAndChangeAvailabilitySeparate() {
        let time=Date(timeIntervalSince1970:100)
        let quote=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:90,
                        sourceTime:time,fetchedAt:time)
        let stats=HeatmapFooterStatistics(symbols:["AAPL","MSFT","NVDA"],quotes:["AAPL":quote]) {
            $0=="MSFT" ? 1 : nil
        }
        XCTAssertEqual(stats.count,3)
        XCTAssertEqual(stats.priced,1)
        XCTAssertEqual(stats.colored,1)
        XCTAssertEqual(stats.latest,time)
    }
}
