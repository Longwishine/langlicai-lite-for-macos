import XCTest
@testable import NativeLite

final class HeatmapRefreshTests:XCTestCase {
    private static func quote(_ symbol:String) -> Quote {
        let date=Date(timeIntervalSince1970:1_700_000_000)
        return Quote(symbol:symbol,name:symbol,price:100,previousClose:95,sourceTime:date,fetchedAt:date)
    }
    @MainActor func testBatchesPublishIndependentlyAndRetainFailureCount() async {
        let symbols=(0..<130).map {"S\($0)"}
        var batches:[[String]]=[]
        let report=await HeatmapProgressLoader.fetch(symbols,request:{ batch in
            if batch.first=="S60" { throw URLError(.timedOut) }
            if batch.first=="S120" { try await Task.sleep(for:.milliseconds(20)) }
            return Dictionary(uniqueKeysWithValues:batch.map {($0,Self.quote($0))})
        },progress:{ batch in batches.append(batch.keys.sorted()) })
        XCTAssertEqual(report.received,70)
        XCTAssertEqual(report.failedBatches,1)
        XCTAssertEqual(batches.map(\.count).reduce(0,+),70)
    }
    @MainActor func testCancelledRefreshDoesNotPublish() async {
        var updates=0
        let task=Task { @MainActor in
            await HeatmapProgressLoader.fetch(["AAPL"],request:{ batch in
                try await Task.sleep(for:.seconds(1))
                return [batch[0]:Self.quote(batch[0])]
            },progress:{ _ in updates+=1 })
        }
        task.cancel()
        _=await task.value
        XCTAssertEqual(updates,0)
    }
    func testHistoryTargetsOnlySelectedIndustry() {
        let quotes=Dictionary(uniqueKeysWithValues:["AAPL","MSFT","JPM"].map {($0,Self.quote($0))})
        XCTAssertEqual(Set(HeatmapHistoryPlan.selected(quotes,symbols:["AAPL","MSFT"]).keys),["AAPL","MSFT"])
        XCTAssertTrue(HeatmapHistoryPlan.selected(quotes,symbols:[]).isEmpty)
    }
    func testHistoryReportIncludesDirectAndFetchedValues() {
        XCTAssertEqual(HeatmapHistoryPlan.resolvedCount(total:10,requested:0,returned:0),10)
        XCTAssertEqual(HeatmapHistoryPlan.resolvedCount(total:10,requested:6,returned:3),7)
        XCTAssertEqual(HeatmapHistoryPlan.resolvedCount(total:10,requested:10,returned:0),0)
        XCTAssertEqual(HeatmapHistoryPlan.resolvedCount(total:10,requested:2,returned:20),10)
    }
    func testFullscreenButtonZoomClampsAndKeepsCenter() {
        XCTAssertEqual(HeatmapPageViewport.steppedZoom(1,direction:-1),1)
        XCTAssertEqual(HeatmapPageViewport.steppedZoom(9,direction:1),10)
        XCTAssertEqual(HeatmapPageViewport.steppedZoom(.nan,direction:1),1)
        let size=CGSize(width:400,height:600), center=CGPoint(x:200,y:300)
        let zoom=HeatmapPageViewport.steppedZoom(1,direction:1)
        let pan=HeatmapPageViewport.zoomPan(.zero,from:1,to:zoom,at:center,size:size)
        XCTAssertEqual(pan.width,-100,accuracy:0.001)
        XCTAssertEqual(pan.height,-150,accuracy:0.001)
        let restored=HeatmapPageViewport.zoomPan(pan,from:zoom,to:1,at:center,size:size)
        XCTAssertEqual(restored,.zero)
    }
}
