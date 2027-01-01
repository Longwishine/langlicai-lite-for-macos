import XCTest
@testable import NativeLite

private actor HistoryCalls {
    private(set) var count=0
    func record() { count+=1 }
}

final class PortfolioHistoryCacheTests:XCTestCase {
    func testConcurrentRequestsShareOneLoadAndPeriodsStaySeparate() async {
        let cache=PortfolioHistoryCache(), calls=HistoryCalls()
        let point=TrendBar(date:Date(timeIntervalSince1970:1_700_000_000),
                           open:10,high:12,low:9,close:11)
        let results=await withTaskGroup(of:[TrendBar].self,returning:[[TrendBar]].self) { group in
            for _ in 0..<12 {
                group.addTask {
                    await cache.load(symbol:"TEST",period:"candle:month") {
                        await calls.record()
                        try? await Task.sleep(nanoseconds:50_000_000)
                        return [point]
                    }
                }
            }
            var out:[[TrendBar]]=[]
            for await result in group { out.append(result) }
            return out
        }
        XCTAssertTrue(results.allSatisfy {$0==[point]})
        let firstCount=await calls.count
        XCTAssertEqual(firstCount,1)
        _=await cache.load(symbol:"TEST",period:"candle:day") {
            await calls.record()
            return [point]
        }
        let finalCount=await calls.count
        XCTAssertEqual(finalCount,2)
    }

    func testEmptyResponseDoesNotImmediatelyRepeatRequest() async {
        let cache=PortfolioHistoryCache(), calls=HistoryCalls()
        for _ in 0..<3 {
            _=await cache.load(symbol:"TEST",period:"minutes1d") {
                await calls.record()
                return []
            }
        }
        let count=await calls.count
        XCTAssertEqual(count,1)
    }
}
