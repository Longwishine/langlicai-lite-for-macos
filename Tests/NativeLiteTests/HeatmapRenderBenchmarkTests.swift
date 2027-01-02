import XCTest
import SwiftUI
@testable import NativeLite

private struct LegacyMapBenchmark:View {
    let tiles:[MapTile]
    let size:CGSize
    var body:some View {
        ZStack(alignment:.topLeading) {
            ForEach(Array(tiles.enumerated()),id:\.offset) { i,tile in
                let r=HeatmapViewport.inset(tile.rect)
                Button {} label:{
                    HeatmapTileLabel(stock:tile.stock,value:Double(i%81-40)/10,width:r.width,height:r.height,group:false)
                        .foregroundStyle(.white).frame(width:r.width,height:r.height)
                        .background(HeatmapPalette.displayColor(Double(i%81-40)/10,dark:true))
                }.buttonStyle(.plain)
                    .contextMenu { Button("查看详情") {}; Button("加入自选") {} }
                    .onLongPressGesture(minimumDuration:0.55) {}
                    .position(x:r.midX,y:r.midY)
            }
        }.frame(width:size.width,height:size.height).clipped()
    }
}

final class HeatmapRenderBenchmarkTests:XCTestCase {
    @MainActor func testHoverPublishesOnlyWhenTileChanges() async {
        let preview=HeatmapHoverState()
        let stocks=Array(CatalogStock.us.prefix(2))
        guard stocks.count==2 else { XCTFail("Missing catalog"); return }
        var updates=0
        let subscription=preview.objectWillChange.sink { updates+=1 }
        for _ in 0..<1000 { preview.show(stocks[0]) }
        preview.show(stocks[1])
        preview.clear()
        preview.clear()
        XCTAssertEqual(updates,3)
        withExtendedLifetime(subscription) {}
    }
    private func renderRows(_ stocks:[CatalogStock]) -> [HeatmapRenderRow] {
        stocks.enumerated().map { i,stock in
            let layout=HeatmapLayoutRow(stock:stock,weight:1e12*exp(-Double(i)/100),
                                        section:nil,sectionTitle:"")
            return HeatmapRenderRow(layout:layout,value:Double(i%81-40)/10,capitalization:100,favorite:i%11==0)
        }
    }
    func testFlatLayoutAndTransformedHitMatchLegacy() {
        let rows=renderRows(Array(CatalogStock.us.prefix(100)))
        let size=CGSize(width:900,height:520)
        let layout=HeatmapRenderLayout(key:HeatmapLayoutKey(rows:rows.map(\.layout),size:size,precise:true))
        let legacy=tileLayout(rows.map {($0.layout.stock,$0.layout.weight)},in:CGRect(origin:.zero,size:size))
        XCTAssertEqual(layout.tiles.count,legacy.count)
        for (tile,old) in zip(layout.tiles,legacy) {
            XCTAssertEqual(tile.id,old.stock.id)
            XCTAssertEqual(tile.rect,old.rect)
            let pan=CGSize(width:-10,height:-20), zoom:CGFloat=2
            let point=CGPoint(x:tile.rect.midX*zoom+pan.width,y:tile.rect.midY*zoom+pan.height)
            if CGRect(origin:.zero,size:size).contains(point) {
                XCTAssertEqual(layout.hit(point,zoom:zoom,pan:pan)?.id,tile.id)
            }
        }
    }
    func testIndexedViewportMatchesFullScanAtEveryZoom() {
        let rows=renderRows(CatalogStock.us).enumerated().map { i,row in
            HeatmapLayoutRow(stock:row.layout.stock,weight:row.layout.weight,
                             section:String(i%8),sectionTitle:"行业 \(i%8)")
        }
        let size=CGSize(width:1100,height:660), viewport=CGRect(origin:.zero,size:size)
        let layout=HeatmapRenderLayout(key:HeatmapLayoutKey(rows:rows,size:size,precise:true))
        for zoom:CGFloat in [1,1.25,2,4,10] {
            for fraction:CGFloat in [0,0.25,0.5,0.75,1] {
                let pan=CGSize(width:-size.width*(zoom-1)*fraction,
                               height:-size.height*(zoom-1)*(1-fraction))
                let expected=layout.tiles.filter {
                    HeatmapViewport.screenRect($0.rect,zoom:zoom,pan:pan).intersects(viewport)
                }
                let actual=layout.visibleTiles(in:viewport,zoom:zoom,pan:pan)
                XCTAssertEqual(actual.map(\.rect),expected.map(\.rect))
            }
        }
        XCTAssertTrue(layout.visibleTiles(in:viewport,zoom:0,pan:.zero).isEmpty)
        XCTAssertTrue(layout.visibleTiles(in:viewport,zoom:1,pan:CGSize(width:2000,height:0)).isEmpty)
    }
    @MainActor func testCanvasLayoutAndRenderBenchmark() async throws {
        guard ProcessInfo.processInfo.environment["HEATMAP_PERF"]=="1" else { throw XCTSkip("Opt-in benchmark") }
        let stocks=CatalogStock.us
        let size=CGSize(width:1100,height:660)
        for count in [526,1000] {
            let rows=renderRows(Array((stocks+stocks).prefix(count)))
            let key=HeatmapLayoutKey(rows:rows.map(\.layout),size:size,precise:true)
            let start=CFAbsoluteTimeGetCurrent()
            var layout=HeatmapRenderLayout(key:key)
            for _ in 0..<20 { layout=HeatmapRenderLayout(key:key) }
            let layoutMs=(CFAbsoluteTimeGetCurrent()-start)*1000/21
            let values=HeatmapRenderValues(rows)
            let drawStart=CFAbsoluteTimeGetCurrent()
            let image=ImageRenderer(content:HeatmapCanvasView(layout:layout,values:values,zoom:1,pan:.zero,
                dark:true,highlight:false).frame(width:size.width,height:size.height)).cgImage
            let drawMs=(CFAbsoluteTimeGetCurrent()-drawStart)*1000
            XCTAssertNotNil(image)
            let decodeStart=CFAbsoluteTimeGetCurrent()
            await HeatmapBadgeImages.shared.prepare(rows.map {$0.layout.stock.id})
            let decodeMs=(CFAbsoluteTimeGetCurrent()-decodeStart)*1000
            let warmStart=CFAbsoluteTimeGetCurrent()
            let warm=ImageRenderer(content:HeatmapCanvasView(layout:layout,values:values,zoom:1,pan:.zero,
                dark:true,highlight:false).frame(width:size.width,height:size.height)).cgImage
            let warmMs=(CFAbsoluteTimeGetCurrent()-warmStart)*1000
            XCTAssertNotNil(warm)
            print("HEATMAP_CANVAS count=\(count) layout_ms=\(layoutMs) first_ms=\(drawMs) background_decode_ms=\(decodeMs) warm_ms=\(warmMs)")
        }
    }
    @MainActor func testZoomFrameRenderBenchmark() async throws {
        guard ProcessInfo.processInfo.environment["HEATMAP_PERF"]=="1" else { throw XCTSkip("Opt-in benchmark") }
        let rows=renderRows(CatalogStock.us), size=CGSize(width:1100,height:660)
        let layout=HeatmapRenderLayout(key:HeatmapLayoutKey(rows:rows.map(\.layout),size:size,precise:true))
        let values=HeatmapRenderValues(rows)
        await HeatmapBadgeImages.shared.prepare(rows.map {$0.layout.stock.id})
        let center=CGPoint(x:size.width/2,y:size.height/2)
        let scales=(0...12).map {1+CGFloat($0)*0.125}
        var timings:[Double]=[], zoom:CGFloat=1, pan=CGSize.zero
        for next in scales+scales.reversed() {
            pan=HeatmapPageViewport.zoomPan(pan,from:zoom,to:next,at:center,size:size)
            zoom=next
            let start=CFAbsoluteTimeGetCurrent()
            let image=ImageRenderer(content:HeatmapCanvasView(layout:layout,values:values,zoom:zoom,pan:pan,
                dark:true,highlight:false).frame(width:size.width,height:size.height)).cgImage
            timings.append((CFAbsoluteTimeGetCurrent()-start)*1000)
            XCTAssertNotNil(image)
        }
        let sorted=timings.sorted()
        print("HEATMAP_ZOOM_FRAMES count=\(rows.count) frames=\(timings.count) median_ms=\(sorted[sorted.count/2]) p95_ms=\(sorted[Int(Double(sorted.count-1)*0.95)]) max_ms=\(sorted.last ?? 0)")
    }
    @MainActor func testLegacyLayoutAndRenderBenchmark() async throws {
        guard ProcessInfo.processInfo.environment["HEATMAP_PERF"]=="1" else { throw XCTSkip("Opt-in benchmark") }
        let stocks=CatalogStock.us
        XCTAssertEqual(stocks.count,526)
        let size=CGSize(width:1100,height:660), bounds=CGRect(origin:.zero,size:size)
        for count in [526,1000] {
            let rows=Array((stocks+stocks).prefix(count)).enumerated().map {i,s in
                (s,1e12*exp(-Double(i)/100))
            }
            let start=CFAbsoluteTimeGetCurrent()
            var tiles:[MapTile]=[]
            for _ in 0..<20 { tiles=tileLayout(rows,in:bounds) }
            let layout=(CFAbsoluteTimeGetCurrent()-start)/20
            let renderStart=CFAbsoluteTimeGetCurrent()
            let image=ImageRenderer(content:LegacyMapBenchmark(tiles:tiles,size:size)).cgImage
            let render=CFAbsoluteTimeGetCurrent()-renderStart
            XCTAssertNotNil(image)
            print("HEATMAP_BASELINE count=\(count) layout_ms=\(layout*1000) render_ms=\(render*1000)")
        }
    }
}
