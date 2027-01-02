import XCTest
@testable import NativeLite

final class FinancialPlotCacheTests:XCTestCase {
    func testFiveDayProjectionReuseBenchmark() {
        let start=Date(timeIntervalSince1970:1_800_000_000)
        let bars=(0..<1770).map { i -> TrendBar in
            let date=start.addingTimeInterval(Double(i)*60), value=1000+sin(Double(i)/31)*12
            let inputs=(0..<12).map { TrendValuationInput(positionIndex:$0,currency:.usd,
                observedAt:date,source:"腾讯",carried:false) }
            return TrendBar(date:date,open:value,high:value+1,low:value-1,close:value,valuationInputs:inputs)
        }
        let input=FinancialPlotInput(bars:bars,range:.fiveDays,markets:[.usd],rate:1,stock:false,indexZone:nil)
        let cache=FinancialPlotCache()
        _=cache.resolve(input)
        let reuseStart=ProcessInfo.processInfo.systemUptime
        for _ in 0..<200 { _=cache.resolve(input) }
        let reuse=(ProcessInfo.processInfo.systemUptime-reuseStart)/200
        let rebuildStart=ProcessInfo.processInfo.systemUptime
        for _ in 0..<10 { _=input.make() }
        let rebuild=(ProcessInfo.processInfo.systemUptime-rebuildStart)/10
        print("FINANCIAL five-day projection reuse \(reuse*1000) ms, rebuild \(rebuild*1000) ms")
        XCTAssertEqual(cache.resolve(input).bars.count,1770)
    }
    func testInitialRenderAndHoverReuseProjectionUntilDataChanges() {
        var builds=0
        let cache=FinancialPlotCache { input in builds+=1; return input.make() }
        let date=Date(timeIntervalSince1970:1_800_000_000)
        let bars=[TrendBar(date:date,open:100,high:103,low:99,close:102)]
        let input=FinancialPlotInput(bars:bars,range:.daily,markets:[.usd],rate:1,stock:false,indexZone:nil)
        _=cache.resolve(input)
        for _ in 0..<500 { _=cache.resolve(input) }
        XCTAssertEqual(builds,1)
        var changed=bars
        changed[0].close=103
        _=cache.resolve(FinancialPlotInput(bars:changed,range:.daily,markets:[.usd],rate:1,stock:false,indexZone:nil))
        XCTAssertEqual(builds,2)
        _=cache.resolve(FinancialPlotInput(bars:changed,range:.daily,markets:[.usd],rate:7,stock:false,indexZone:nil))
        XCTAssertEqual(builds,3)
    }
}
