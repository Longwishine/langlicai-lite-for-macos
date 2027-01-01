import XCTest
@testable import NativeLite

private actor RequestCounts {
    var active=0, peak=0, completed=0
    func begin() { active+=1; peak=max(peak,active) }
    func end() { active-=1; completed+=1 }
    func result() -> (Int,Int,Int) { (active,peak,completed) }
}

final class MinuteRequestLimiterTests:XCTestCase {
    func testLimitsConcurrentLoadsAndReleasesEveryPermit() async {
        for limit in [0,1,6] {
            let limiter=MinuteRequestLimiter(limit:limit), counts=RequestCounts()
            await withTaskGroup(of:Void.self) { group in
                for _ in 0..<24 {
                    group.addTask {
                        await limiter.run {
                            await counts.begin()
                            try? await Task.sleep(nanoseconds:10_000_000)
                            await counts.end()
                        }
                    }
                }
            }
            let (active,peak,completed)=await counts.result()
            XCTAssertEqual(active,0)
            XCTAssertLessThanOrEqual(peak,max(1,limit))
            XCTAssertEqual(completed,24)
        }
    }
}
