import XCTest
@testable import NativeLite

final class HeatmapSnapshotCacheTests:XCTestCase {
    func testUnpricedRowsKeepGeometryAndHaveNoReturnColor() {
        let stock=CatalogStock(id:"AAPL",name:"苹果",group:"科技")
        let row=HeatmapLayoutRow(stock:stock,weight:100,section:"45",sectionTitle:"科技")
        let values=HeatmapRenderValues([HeatmapRenderRow(layout:row,value:nil,capitalization:100,favorite:false)])
        let layout=HeatmapRenderLayout(key:HeatmapLayoutKey(rows:[row],
            size:CGSize(width:800,height:500),precise:true))
        XCTAssertNil(values.rows["AAPL"]?.value)
        XCTAssertEqual(values.rows["AAPL"]?.percent,"—")
        XCTAssertNil(values.groups["45"])
        XCTAssertTrue(layout.tiles.contains { $0.id=="AAPL" && $0.rect.width>0 && $0.rect.height>0 })
    }
    func testRenderSnapshotFormatsStockAndGroupChangesOnce() {
        let stocks=[CatalogStock(id:"AAPL",name:"苹果",group:"科技"),CatalogStock(id:"MSFT",name:"微软",group:"科技")]
        let rows=stocks.enumerated().map { i,stock in
            HeatmapRenderRow(layout:HeatmapLayoutRow(stock:stock,weight:1,section:"45",sectionTitle:"科技"),
                value:i==0 ? 1 : 3,capitalization:i==0 ? 100 : 300,favorite:false)
        }
        let snapshot=HeatmapRenderValues(rows)
        XCTAssertEqual(snapshot.rows["AAPL"]?.percent,"+1.00%")
        XCTAssertEqual(snapshot.groupPercents["45"],"+2.50%")
        XCTAssertEqual(HeatmapTileLabel.formatPercent(nil),"—")
        XCTAssertEqual(HeatmapTileLabel.formatPercent(.nan),"—")
        XCTAssertEqual(HeatmapTileLabel.formatPercent(-0.001),"0.00%")
        XCTAssertEqual(HeatmapTileLabel.formatPercent(-1.25),"-1.25%")
    }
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
        var regular=key(), smart=key()
        regular.displayMode="regular"; smart.displayMode="smart"
        XCTAssertNotEqual(regular,smart)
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
