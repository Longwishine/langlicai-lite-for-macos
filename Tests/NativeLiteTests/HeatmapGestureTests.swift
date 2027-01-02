import XCTest
@testable import NativeLite

final class HeatmapGestureTests:XCTestCase {
    private func layout(_ weights:[Double]) -> HeatmapRenderLayout {
        let rows=zip(Array(CatalogStock.us.prefix(2)),weights).map { stock,weight in
            HeatmapLayoutRow(stock:stock,weight:weight,section:nil,sectionTitle:"")
        }
        return HeatmapRenderLayout(key:HeatmapLayoutKey(rows:rows,size:CGSize(width:400,height:200),precise:true))
    }
    func testRefreshKeepsPressedTileUntilRelease() {
        let initial=layout([9,1]), refreshed=layout([1,9])
        let point=CGPoint(x:200,y:100)
        let original=initial.hit(point,zoom:1,pan:.zero)?.id
        XCTAssertNotNil(original)
        XCTAssertNotEqual(original,refreshed.hit(point,zoom:1,pan:.zero)?.id)
        var gate=HeatmapGestureSnapshot<HeatmapRenderLayout>()
        gate.begin(initial)
        XCTAssertEqual(gate.resolve(refreshed).hit(point,zoom:1,pan:.zero)?.id,original)
        gate.end()
        XCTAssertEqual(gate.resolve(refreshed).hit(point,zoom:1,pan:.zero)?.id,
                       refreshed.hit(point,zoom:1,pan:.zero)?.id)
    }
    func testDragAndCancelReleaseSnapshot() {
        let down=CGPoint(x:10,y:10)
        XCTAssertTrue(HeatmapPointerDistance.withinClickSlop(CGPoint(x:18,y:10),down))
        XCTAssertFalse(HeatmapPointerDistance.withinClickSlop(CGPoint(x:19,y:10),down))
        var gate=HeatmapGestureSnapshot<Int>()
        gate.begin(1)
        gate.begin(2) // Further pointer events cannot replace the pressed layout.
        XCTAssertEqual(gate.resolve(3),1)
        gate.end() // Cancellation and release both clear the snapshot.
        XCTAssertEqual(gate.resolve(3),3)
        gate.end()
        XCTAssertEqual(gate.resolve(4),4)
    }
    func testDragReturningToStartDoesNotBecomeClick() {
        let start=CGPoint(x:10,y:10)
        var path=HeatmapClickPath(start:start)
        XCTAssertTrue(path.permitsClick(at:start))
        path.update(CGPoint(x:19,y:10))
        path.update(start)
        XCTAssertFalse(path.permitsClick(at:start))
    }
}
